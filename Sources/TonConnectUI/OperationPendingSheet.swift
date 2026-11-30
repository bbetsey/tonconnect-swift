import SwiftUI
import TonConnectCore
#if canImport(UIKit)
import UIKit
#endif

/// Operation modal (ActionsModal parity from @tonconnect/ui), now the single
/// status window for send/sign: pending → ~1.2s pause → jump to the wallet
/// (ret=back brings us back) → animated result. StatusOverlay is retired.
/// The cross/swipe: on pending it closes only the modal (the operation lives on),
/// on a result it acknowledges "seen" (clearOperation).
struct OperationPendingSheetModifier: ViewModifier {
    @ObservedObject var tonConnect: TonConnect
    @State private var isPresented = false

    func body(content: Content) -> some View {
        content
            .onChange(of: tonConnect.operation) { operation in
                isPresented = operation != nil
            }
            .sheet(isPresented: $isPresented, onDismiss: {
                if let operation = tonConnect.operation, !operation.isPendingState {
                    tonConnect.clearOperation() // swiping a result away = "seen"
                }
            }) {
                OperationSheet(tonConnect: tonConnect)
            }
    }
}

public extension View {
    /// Attached to the app root: one modal for all operations.
    func tonConnectOperationSheet(_ tonConnect: TonConnect) -> some View {
        modifier(OperationPendingSheetModifier(tonConnect: tonConnect))
    }
}

private extension OperationState {
    var isPendingState: Bool {
        if case .pending = self { return true }
        return false
    }

    /// The operation while it is pending or has just succeeded: the two states
    /// the sheet shows as one view.
    var progress: (kind: OperationKind, isSuccess: Bool)? {
        switch self {
        case .pending(let kind): return (kind, false)
        case .success(let kind): return (kind, true)
        default: return nil
        }
    }
}

private struct OperationSheet: View {
    @ObservedObject var tonConnect: TonConnect
    @StateObject private var loader = WalletsListLoader()
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// The operation we already jumped to the wallet for. `.task(id:)` restarts on
    /// every view re-appearance (returning from the wallet, a re-presented sheet),
    /// and a second wake deeplink resets wallets that show a "waiting for request"
    /// placeholder — the request screen visibly flips back to a skeleton.
    @State private var jumpedForOperation: OperationState?
    /// Where the badge stood while the operation was pending, in the sheet's coordinates.
    @State private var waitingBadgeCenter: CGPoint?

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Spacer()
                Button { dismiss() } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 17, weight: .medium))
                        .foregroundStyle(.primary)
                        .frame(width: 44, height: 44)
                        .tcCircleGlassBackground()
                }
                .buttonStyle(.plain)
            }
            .padding(.top, 16)
            .padding(.horizontal, 16)

            Spacer()

            Group {
                if let progress = tonConnect.operation?.progress {
                    // Pending and success are one view: on a success the
                    // pending screen's own icon becomes the result's badge.
                    OperationProgressView(kind: progress.kind, isSuccess: progress.isSuccess,
                                          wallet: connectedWallet,
                                          walletName: tonConnect.connectedWalletName)
                        // One layer, so the badge fades out whole when the sheet
                        // goes: faded separately, the green fill would let the
                        // wallet's picture show through it.
                        .compositingGroup()
                } else {
                    switch tonConnect.operation {
                    case .walletDeclined:
                        DeclinedResultView()
                    case .networkProblem(let message):
                        NetworkProblemResultView(
                            message: message,
                            onRetry: { tonConnect.retryLastOperation() },
                            onClose: { dismiss() }
                        )
                    case .walletError(let message):
                        WalletErrorResultView(message: message, onClose: { dismiss() })
                    default:
                        EmptyView() // the brief moment of the dismiss animation
                    }
                }
            }
            .transition(.asymmetric(
                insertion: .scale(scale: 0.85).combined(with: .opacity),
                removal: .opacity
            ))

            Spacer()

            // Hidden when the consumer opted out of deeplinking into the wallet:
            // the button fires the very same wake link as the automatic jump.
            if case .pending = tonConnect.operation,
               tonConnect.opensWalletAutomatically,
               let link = walletReturnLink {
                Button { openWalletLink(link, fallback: openURL) } label: {
                    // Upstream's light pill: accent text on a faint accent fill.
                    Text("Open wallet")
                        .font(.system(size: 16, weight: .medium))
                        .foregroundStyle(Color.accentColor)
                        .padding(.horizontal, 16)
                        .frame(height: 36)
                        .background(Color.accentColor.opacity(0.12), in: Capsule())
                }
                .tcPressScale(PressScale.smallButton)
                .padding(.bottom, 24)
                // It is drawn towards the icon with the pending texts.
                .transition(SuccessMorph.openWalletButton(reduceMotion: reduceMotion))
            }
        }
        // The success wave covers the whole sheet, safe area included, and
        // starts on the badge's ring wherever the layout puts it. The reader
        // is there while pending too: it notes where the icon waits, which is
        // where the dots start gathering before the icon has travelled.
        .overlayPreferenceValue(SuccessWaveOriginKey.self) { origin in
            GeometryReader { proxy in
                let center = origin.map { proxy[$0.center] }
                ZStack {
                    if case .success = tonConnect.operation, !reduceMotion, let origin, let center {
                        SuccessWaveView(center: center, waitingCenter: waitingBadgeCenter ?? center,
                                        startRadius: origin.startRadius)
                    }
                    if case .pending = tonConnect.operation, !reduceMotion, let center {
                        SuccessWaveWarmUpView(center: center)
                    }
                }
                .frame(width: proxy.size.width, height: proxy.size.height)
                .onAppear { noteWaitingBadge(at: center) }
                .onChange(of: center) { noteWaitingBadge(at: $0) }
            }
            .ignoresSafeArea()
            .allowsHitTesting(false)
        }
        .presentationDetents([.height(360)])
        .presentationDragIndicator(.hidden)
        .animation(operationAnimation, value: tonConnect.operation)
        .onAppear { loader.load() }
        // The timing conductor. id = operation: a state change cancels the old task
        // and starts a new one — the pre-wallet pause cannot outlive an arriving result.
        .task(id: tonConnect.operation) {
            switch tonConnect.operation {
            case .pending:
                // Exactly one wake per operation (see jumpedForOperation).
                guard jumpedForOperation != tonConnect.operation else { break }
                // SDK parity (onRequestSent → redirectAfterRequestSent): wake the
                // wallet only once the bridge accepted the request. Waking earlier
                // leaves wallets that show a "waiting for request" placeholder
                // spinning until they give up with "Dapp Not Responding" — and
                // backgrounding us mid-POST can stall the delivery itself.
                // The ceiling keeps engines that never emit .requestSent (JSCore)
                // on the previous timer-based behaviour.
                let deadline = Date().addingTimeInterval(5)
                while !tonConnect.isOperationRequestSent, Date() < deadline {
                    try? await Task.sleep(nanoseconds: 50_000_000)
                }
                // A short beat so the user can read the sheet before the jump.
                try? await Task.sleep(nanoseconds: 400_000_000)
                if case .pending = tonConnect.operation,
                   tonConnect.opensWalletAutomatically,
                   let link = walletReturnLink {
                    jumpedForOperation = tonConnect.operation
                    openWalletLink(link, fallback: openURL)
                }
            case .success:
                // Auto-dismiss on success: the morph (SuccessMorph) and the wave
                // (SuccessWave.duration, 1.3s) both end before it.
                try? await Task.sleep(nanoseconds: 1_800_000_000)
                tonConnect.clearOperation()
            default:
                break // declined/network wait for an explicit user action
            }
        }
    }

    private func noteWaitingBadge(at center: CGPoint?) {
        guard case .pending = tonConnect.operation, let center else { return }
        waitingBadgeCenter = center
    }

    /// How a change of the operation moves the sheet's content: on a success
    /// the icon travels to the badge's place, anything else settles on a spring.
    private var operationAnimation: Animation? {
        guard case .success = tonConnect.operation else {
            return .spring(response: 0.35, dampingFraction: 0.8)
        }
        return SuccessMorph.gather(reduceMotion: reduceMotion)
    }

    /// The link that wakes the connected wallet for the pending request
    /// (the Telegram special case lives in WalletsListEntry.wakeLink).
    private var walletReturnLink: URL? {
        connectedWallet?.wakeLink(returnStrategy: tonConnect.returnStrategy)
    }

    /// The connected wallet's entry in the wallets list, once the list is loaded.
    private var connectedWallet: WalletsListEntry? {
        guard let name = tonConnect.connectedWalletName else { return nil }
        return WalletsListEntry.matching(walletName: name, in: loader.wallets)
    }
}

// MARK: - results (steps 3-4)

/// The pending screen and the success it turns into, as one view: the wallet's
/// icon in its waiting ring (or the spinner, for a wallet the list does not
/// know) with the pending texts under it, and on a success the same icon as a
/// green badge with the result's title. Timings are ``SuccessMorph``'s.
private struct OperationProgressView: View {
    let kind: OperationKind
    let isSuccess: Bool
    /// The connected wallet's entry in the wallets list, once the list knows it.
    let wallet: WalletsListEntry?
    let walletName: String?

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// The inhale and the exhale: squeezed on the way, swollen for a moment
    /// as the wave leaves (``SuccessMorph/badgeScaleTarget(at:)``).
    @State private var badgeScale: CGFloat = 1

    var body: some View {
        VStack(spacing: 0) {
            // In a stack of its own, so that the spinner giving way to the
            // icon once the wallets list loads keeps its own plain fade.
            ZStack { badge }
                .scaleEffect(badgeScale)
                .anchorPreference(key: SuccessWaveOriginKey.self, value: .center) { center in
                    SuccessWaveOrigin(center: center, startRadius: SuccessWave.startRadius)
                }
                .padding(.bottom, badgeGap)
                // One view from pending to success, so the icon itself travels
                // and changes. With Reduce Motion the result's badge is a new
                // view instead: it fades in at its place and nothing travels.
                .id(reduceMotion && isSuccess)
                .transition(SuccessMorph.reducedBadge)
            if isSuccess {
                Text(kind == .sendTransaction ? "Transaction sent" : "Data signed")
                    .font(.title3.weight(.bold))
                    .transition(SuccessMorph.resultTitle(reduceMotion: reduceMotion))
            } else {
                VStack(spacing: 0) {
                    Text(pendingTitle)
                        .font(.title3.weight(.bold))
                        .multilineTextAlignment(.center)
                    Text("It will only take a moment.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .padding(.top, 4)
                }
                .transition(SuccessMorph.pendingTexts(reduceMotion: reduceMotion))
            }
        }
        // The full width whatever the texts are: a text on its way out is
        // placed by this view's leading edge, and would slide sideways if the
        // view narrowed to the result's shorter title.
        .frame(maxWidth: .infinity)
        .task(id: isSuccess) {
            guard isSuccess else {
                badgeScale = 1
                return
            }
            let moves = !reduceMotion
            if moves {
                withAnimation(SuccessMorph.inhale) { badgeScale = SuccessMorph.inhaleScale }
            }
            // The haptic and the badge's push land with the wave leaving it.
            try? await Task.sleep(for: .seconds(SuccessMorph.hapticDelay(reduceMotion: reduceMotion)))
            guard !Task.isCancelled else { return }
            notifyHaptic(.success)
            guard moves else { return }
            withAnimation(SuccessMorph.exhaleRise) { badgeScale = SuccessMorph.exhaleScale }
            try? await Task.sleep(for: .seconds(SuccessMorph.exhaleRiseDuration))
            guard !Task.isCancelled else { return }
            withAnimation(SuccessMorph.exhaleSettle) { badgeScale = 1 }
        }
    }

    @ViewBuilder
    private var badge: some View {
        // Upstream shows the connected wallet's icon in the ring the picker's
        // wait screen has; the spinner stays for a wallet the list does not know.
        if let wallet {
            WalletStatusIcon(status: isSuccess ? .success : .waiting, round: isRound) {
                AsyncImage(url: wallet.image) { image in
                    image.resizable().aspectRatio(contentMode: .fit)
                } placeholder: {
                    TCSpinner(size: 14)
                }
            }
            .transition(.opacity)
        } else {
            SpinnerStatusBadge(isSuccess: isSuccess)
                .transition(.opacity)
        }
    }

    /// The badge is a circle for Telegram's round icon and for the spinner.
    private var isRound: Bool {
        guard let wallet else { return true }
        return wallet.appName == WalletPickerHomeLayout.telegramAppName
    }

    private var badgeGap: CGFloat {
        wallet == nil && !isSuccess ? 24 : 16
    }

    private var pendingTitle: String {
        let wallet = walletName ?? "your wallet"
        return kind == .signData
            ? "Confirm the request\nin \(wallet)"
            : "Confirm the transaction\nin \(wallet)"
    }
}

/// The spinner of a wallet the list does not know, and the round success badge
/// it becomes: the spinner fades as a ring of its size closes round it and
/// grows into the badge, which fills green under a white checkmark.
private struct SpinnerStatusBadge: View {
    var isSuccess: Bool

    private static let spinnerSize: CGFloat = 44

    var body: some View {
        let side = isSuccess ? WalletStatusIconMetrics.boxSize : Self.spinnerSize
        ZStack {
            TCSpinner(size: Self.spinnerSize)
                .opacity(isSuccess ? 0 : 1)
            WalletStatusIcon(status: isSuccess ? .success : .waiting, round: true) { Color.clear }
                .scaleEffect(isSuccess ? 1 : Self.spinnerSize / WalletStatusIconMetrics.boxSize)
                .opacity(isSuccess ? 1 : 0)
        }
        .frame(width: side, height: side)
    }
}

/// Declined: a palm with a soft spring — neutral tone, the user changed their own mind.
private struct DeclinedResultView: View {
    @State private var scale: CGFloat = 0.5

    var body: some View {
        VStack(spacing: 0) {
            Image(systemName: "hand.raised.fill")
                .font(.system(size: 52))
                .foregroundStyle(Color(.systemOrange))
                .scaleEffect(scale)
                .padding(.bottom, 24)
            Text("Declined in wallet")
                .font(.title3.weight(.bold))
        }
        .onAppear {
            withAnimation(.spring(response: 0.4, dampingFraction: 0.55)) { scale = 1 }
            notifyHaptic(.warning)
        }
    }
}

/// Network: a red glyph + Retry (the only outcome with a retry).
private struct NetworkProblemResultView: View {
    let message: String
    let onRetry: () -> Void
    let onClose: () -> Void
    @State private var scale: CGFloat = 0.5

    var body: some View {
        VStack(spacing: 0) {
            Image(systemName: "wifi.slash")
                .font(.system(size: 52))
                .foregroundStyle(Color(.systemRed))
                .scaleEffect(scale)
                .padding(.bottom, 24)
            Text("Connection lost")
                .font(.title3.weight(.bold))
            Text(message)
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(2)
                .multilineTextAlignment(.center)
                .padding(.top, 4)
                .padding(.horizontal, 32)
            HStack(spacing: 12) {
                Button("Close") { onClose() }
                    .tcSecondaryButtonStyle()
                Button("Retry") { onRetry() }
                    .tcProminentButtonStyle()
            }
            .padding(.top, 20)
        }
        .onAppear {
            withAnimation(.spring(response: 0.4, dampingFraction: 0.55)) { scale = 1 }
            notifyHaptic(.error)
        }
    }
}

/// Wallet error: the wallet got the request and refused to carry it out. Red like
/// a network problem, but the only button is Close — Retry would send the very
/// same request into the very same refusal.
private struct WalletErrorResultView: View {
    let message: String
    let onClose: () -> Void
    @State private var scale: CGFloat = 0.5

    var body: some View {
        VStack(spacing: 0) {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.system(size: 52))
                .foregroundStyle(Color(.systemRed))
                .scaleEffect(scale)
                .padding(.bottom, 24)
            Text("Wallet couldn't complete it")
                .font(.title3.weight(.bold))
                .multilineTextAlignment(.center)
            // A wallet may send an error with no message at all (ErrorBody.message
            // is optional on the wire) — an empty caption would just push the button down.
            if !message.isEmpty {
                Text(message)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
                    .multilineTextAlignment(.center)
                    .padding(.top, 4)
                    .padding(.horizontal, 32)
            }
            Button("Close") { onClose() }
                .tcSecondaryButtonStyle()
                .padding(.top, 20)
        }
        .onAppear {
            withAnimation(.spring(response: 0.4, dampingFraction: 0.55)) { scale = 1 }
            notifyHaptic(.error)
        }
    }
}

/// Result haptics — iOS-only; on macOS (tests) it compiles to a no-op.
private func notifyHaptic(_ type: HapticType) {
    #if canImport(UIKit)
    let generator = UINotificationFeedbackGenerator()
    switch type {
    case .success: generator.notificationOccurred(.success)
    case .warning: generator.notificationOccurred(.warning)
    case .error: generator.notificationOccurred(.error)
    }
    #endif
}
private enum HapticType { case success, warning, error }
