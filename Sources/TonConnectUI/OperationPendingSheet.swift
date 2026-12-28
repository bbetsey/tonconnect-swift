import SwiftUI
import TonConnectCore
#if canImport(UIKit)
import UIKit
#endif

/// The operation sheet for send and sign: the pending screen, a jump to the
/// wallet once the bridge has accepted the request, then the animated result.
/// The cross/swipe: on pending it closes only the sheet (the operation goes on),
/// on a result it marks the result as seen (clearOperation).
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

    /// What the sheet shows for the operation: its kind while the state still
    /// carries one, how it ended (`nil` while pending), and the message of a failure.
    var presentation: (kind: OperationKind?, outcome: OperationOutcome?, message: String) {
        switch self {
        case .pending(let kind): return (kind, nil, "")
        case .success(let kind): return (kind, .success, "")
        case .walletDeclined: return (nil, .declined, "")
        case .networkProblem(let message): return (nil, .networkProblem, message)
        case .walletError(let message): return (nil, .walletError, message)
        }
    }
}

/// The success wave's start in the sheet's coordinates.
private struct SuccessWavePlace: Equatable {
    var center: CGPoint
    var startRadius: CGFloat
}

/// What the sheet's task follows: see `successCount`.
private struct OperationTaskID: Equatable {
    var operation: OperationState?
    var successCount: Int
}

private struct OperationSheet: View {
    @ObservedObject var tonConnect: TonConnect
    @StateObject private var loader = WalletsListLoader()
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    /// Outcomes are shown plainly: the app's choice, or Reduce Motion.
    @Environment(\.tcPlainOutcome) private var reduceMotion
    /// The operation the wallet was already opened for: the wallet is opened at
    /// most once per operation, even when `.task(id:)` restarts.
    @State private var jumpedForOperation: OperationState?
    /// Counts the successes. `operation` alone does not tell a new operation
    /// from the last one: the same kind started right after a success leaves
    /// it at the same `.pending`.
    @State private var successCount = 0
    /// Where the badge stood while the operation was pending, in the sheet's coordinates.
    @State private var waitingBadgeCenter: CGPoint?
    /// Where the success wave left from, kept so that it goes on fading while
    /// the sheet leaves.
    @State private var leavingWave: SuccessWavePlace?
    /// When that wave started.
    @State private var waveStart: Date?

    var body: some View {
        VStack(spacing: 0) {
            Spacer()

            Group {
                // Nothing in the brief moment of the dismiss animation.
                if let shown = tonConnect.operation?.presentation {
                    // Pending and every outcome are one view: the pending
                    // screen's own icon becomes the result's badge, and on a
                    // retry turns back into the icon.
                    OperationProgressView(kind: shown.kind, outcome: shown.outcome, message: shown.message,
                                          wallet: connectedWallet,
                                          walletName: tonConnect.connectedWalletName,
                                          onRetry: { tonConnect.retryLastOperation() },
                                          onClose: { dismiss() })
                        // One layer, so the badge fades out whole when the sheet
                        // goes: faded separately, the green fill would let the
                        // wallet's picture show through it.
                        .compositingGroup()
                        // No wider than `SheetLayout.contentMaxWidth` in a wide
                        // sheet; the wave and its glow still take the whole sheet.
                        .frame(maxWidth: SheetLayout.contentMaxWidth)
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
                    // The same small pill as the picker's Retry.
                    SmallPill(title: "Open wallet", appearance: .primary)
                }
                .tcPressScale(PressScale.smallButton)
                .padding(.bottom, 24)
                // It fades where it stands, both ways.
                .transition(SuccessMorph.openWalletButton(reduceMotion: reduceMotion))
            }
        }
        // The whole sheet's width, so the close button keeps to its corner
        // when the content column is narrower (`SheetLayout.contentMaxWidth`).
        .frame(maxWidth: .infinity)
        // The close button lies over the corner and takes no room in the
        // column, so the icon and its texts are centred in the whole sheet.
        .overlay(alignment: .topTrailing) {
            Button { dismiss() } label: {
                // The close glyph at the sheets' icon size (22pt).
                TCGlyph.close.view
                    .frame(width: TCGlyph.sheetIconSide, height: TCGlyph.sheetIconSide)
                    .foregroundStyle(.primary)
                    .frame(width: 44, height: 44)
                    .tcCircleGlassBackground()
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Close")
            .padding(.top, 16)
            .padding(.trailing, 16)
        }
        // The success wave covers the whole sheet, safe area included, and
        // starts on the badge's ring wherever the layout puts it. The reader
        // is there while pending too: it notes where the icon waits, which is
        // where the dots start gathering before the icon has travelled.
        .overlayPreferenceValue(SuccessWaveOriginKey.self) { origin in
            GeometryReader { proxy in
                let center = origin.map { proxy[$0.center] }
                let wave = successWave(origin: origin, center: center)
                ZStack {
                    if !reduceMotion, let wave {
                        SuccessWaveView(center: wave.center, waitingCenter: waitingBadgeCenter ?? wave.center,
                                        startRadius: wave.startRadius, startedAt: waveStart)
                    }
                    // The other outcomes have their dots and, for a wallet
                    // error, a pulse, but no wave.
                    if let outcome = tonConnect.operation?.presentation.outcome, outcome != .success,
                       !reduceMotion, let origin, let center {
                        OutcomeEffectsView(outcome: outcome, center: center,
                                           waitingCenter: waitingBadgeCenter ?? center,
                                           startRadius: origin.startRadius)
                            .id(outcome)
                    }
                    if case .pending = tonConnect.operation, !reduceMotion, let center {
                        SuccessWaveWarmUpView(center: center)
                        SuctionWarmUp()
                    }
                }
                .frame(width: proxy.size.width, height: proxy.size.height)
                .onAppear { noteWaitingBadge(at: center) }
                .onChange(of: center) { noteWaitingBadge(at: $0) }
                .onChange(of: wave) { noteLeavingWave($0) }
            }
            .ignoresSafeArea()
            .allowsHitTesting(false)
        }
        .presentationDetents([.height(360)])
        .presentationDragIndicator(.hidden)
        .tcSheetBackground()
        .animation(operationAnimation, value: tonConnect.operation)
        .onAppear { loader.load() }
        // After a success the next request is a new operation, with a wake of its own.
        .onReceive(tonConnect.operationResults) { outcome in
            guard case .success(.success) = outcome.result else { return }
            jumpedForOperation = nil
            successCount += 1
        }
        // Keyed by the operation: a state change cancels the old task and starts
        // a new one, so the wait before the jump cannot outlive an arriving result.
        .task(id: OperationTaskID(operation: tonConnect.operation, successCount: successCount)) {
            switch tonConnect.operation {
            case .pending:
                // Exactly one wake per operation (see jumpedForOperation).
                guard jumpedForOperation != tonConnect.operation else { break }
                guard await OperationSheetTiming.waitToOpenWallet(
                    isRequestSent: { tonConnect.isOperationRequestSent }) else { break }
                if case .pending = tonConnect.operation,
                   tonConnect.opensWalletAutomatically,
                   let link = walletReturnLink {
                    jumpedForOperation = tonConnect.operation
                    openWalletLink(link, fallback: openURL)
                }
            case .success:
                await OperationSheetTiming.clearSuccess(of: tonConnect)
            default:
                break // declined/network wait for an explicit user action
            }
        }
    }

    /// The wave's place in the sheet: the badge's while the success shows,
    /// the last one noted once the operation is cleared and the sheet leaves.
    private func successWave(origin: SuccessWaveOrigin?, center: CGPoint?) -> SuccessWavePlace? {
        switch tonConnect.operation {
        case .success:
            guard let origin, let center else { return leavingWave }
            return SuccessWavePlace(center: center, startRadius: origin.startRadius)
        case nil: return leavingWave
        default: return nil
        }
    }

    private func noteLeavingWave(_ wave: SuccessWavePlace?) {
        guard tonConnect.operation != nil else { return }
        leavingWave = wave
        if wave == nil { waveStart = nil } else if waveStart == nil { waveStart = Date() }
    }

    private func noteWaitingBadge(at center: CGPoint?) {
        guard case .pending = tonConnect.operation, let center else { return }
        waitingBadgeCenter = center
    }

    /// How a change of the operation moves the sheet's content: the icon
    /// travels to the badge's place on an outcome and back on a retry; the
    /// sheet's leaving settles on a spring.
    private var operationAnimation: Animation? {
        guard tonConnect.operation != nil else {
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

// MARK: - Results

/// The pending screen and every outcome it turns into, as one view: the
/// wallet's icon in its waiting ring (or the spinner, for a wallet the list
/// does not know) with the pending texts under it, and on an outcome the same
/// icon as a round badge with the result's texts and buttons. A retry turns it
/// back. Timings are ``SuccessMorph``'s and ``OutcomeMotion``'s.
private struct OperationProgressView: View {
    /// `nil` once the operation has failed: the state no longer says what it was.
    let kind: OperationKind?
    /// How the operation ended; `nil` while it is pending.
    let outcome: OperationOutcome?
    /// What a failure says about itself; may be empty.
    let message: String
    /// The connected wallet's entry in the wallets list, once the list knows it.
    let wallet: WalletsListEntry?
    let walletName: String?
    let onRetry: () -> Void
    let onClose: () -> Void

    /// Outcomes are shown plainly: the app's choice, or Reduce Motion.
    @Environment(\.tcPlainOutcome) private var reduceMotion
    /// The inhale and the exhale: squeezed on the way and simply let go, or
    /// on a success wound down to a small disc that bursts out
    /// (``SuccessMorph/badgeScaleTarget(at:)``).
    @State private var badgeScale: CGFloat = 1
    /// The clockwise turn of a success's winding down, in degrees.
    @State private var badgeTurn: Double = 0
    /// The wallet error's shudder, 0...1 (``OutcomeMotion/shakeOffset(progress:)``).
    @State private var shake: CGFloat = 0
    /// The pending title as it last was, and when its copy set off into the
    /// icon; `nil` when nothing is on its way.
    @State private var lastPendingTitle = ""
    @State private var suctionStart: Date?

    var body: some View {
        VStack(spacing: 0) {
            // In a stack of its own, so that the spinner giving way to the
            // icon once the wallets list loads keeps its own plain fade.
            ZStack {
                if reduceMotion { plainBadge } else { badge(status) }
            }
                .rotationEffect(.degrees(badgeTurn))
                .scaleEffect(badgeScale)
                .modifier(ShakeEffect(progress: shake))
                .anchorPreference(key: SuccessWaveOriginKey.self, value: .center) { center in
                    SuccessWaveOrigin(center: center, startRadius: SuccessWave.startRadius)
                }
                .padding(.bottom, badgeGap)
            texts
        }
        // The full width whatever the texts are: a text on its way out is
        // placed by this view's leading edge, and would slide sideways if the
        // view narrowed to the result's shorter title.
        .frame(maxWidth: .infinity)
        .overlay(alignment: .top) { suckedTexts }
        .onChange(of: pendingTitle) { title in
            if outcome == nil { lastPendingTitle = title }
        }
        .task(id: outcome) {
            guard let outcome else {
                // Pending, or pending again after a retry.
                lastPendingTitle = pendingTitle
                suctionStart = nil
                shake = 0
                badgeTurn = 0
                withAnimation(reduceMotion ? nil : SuccessMorph.inhale) { badgeScale = 1 }
                return
            }
            let moves = !reduceMotion
            if moves, Suction.usesShader, !lastPendingTitle.isEmpty { suctionStart = Date() }
            if moves, outcome == .success {
                withAnimation(SuccessMorph.collapse) {
                    badgeScale = SuccessMorph.collapseScale
                    badgeTurn = SuccessMorph.collapseTurn
                }
            } else if moves {
                withAnimation(SuccessMorph.inhale) { badgeScale = SuccessMorph.inhaleScale }
            }
            // The haptic and what the badge does next land together, where
            // the success's wave leaves.
            try? await Task.sleep(for: .seconds(SuccessMorph.hapticDelay(reduceMotion: reduceMotion)))
            guard !Task.isCancelled else { return }
            // The texts' copy has gone into the icon by now.
            suctionStart = nil
            notifyHaptic(Self.haptic(for: outcome))
            guard moves else { return }
            switch outcome {
            case .success:
                // A whole turn: the disc is upright again for its checkmark.
                badgeTurn = 0
                withAnimation(SuccessMorph.exhaleRise) { badgeScale = SuccessMorph.exhaleScale }
                try? await Task.sleep(for: .seconds(SuccessMorph.exhaleRiseDuration))
                guard !Task.isCancelled else { return }
                withAnimation(SuccessMorph.exhaleSettle) { badgeScale = 1 }
            case .declined:
                withAnimation(OutcomeMotion.release) { badgeScale = 1 }
            case .walletError:
                withAnimation(OutcomeMotion.settle) { badgeScale = 1 }
                shake = 0
                withAnimation(.linear(duration: OutcomeMotion.shakeDuration)) { shake = 1 }
            case .networkProblem:
                withAnimation(OutcomeMotion.settle) { badgeScale = 1 }
            }
        }
    }

    private static func haptic(for outcome: OperationOutcome) -> HapticType {
        switch outcome {
        case .success: return .success
        case .declined: return .warning
        case .walletError, .networkProblem: return .error
        }
    }

    private func pendingTexts(title: String) -> some View {
        VStack(spacing: 0) {
            Text(title)
                .font(.title3.weight(.bold))
                .multilineTextAlignment(.center)
            Text("It will only take a moment.")
                .font(.subheadline)
                .tcSecondaryText()
                .padding(.top, 4)
        }
    }

    /// The pending texts' copy on its way into the icon, where the shader
    /// draws it: under the badge, as the texts stood, and moving with it.
    @ViewBuilder
    private var suckedTexts: some View {
        if #available(iOS 17.0, macOS 14.0, *), let library = Suction.shaderLibrary,
           let suctionStart, outcome != nil {
            let side = WalletStatusIconMetrics.boxSize
            // On a success the texts go round the icon as it winds down.
            let winds = outcome == .success
            ShaderSuctionView(start: suctionStart,
                              duration: winds ? SuccessMorph.gatherDuration : SuccessMorph.pendingTextFadeDuration,
                              lift: -(badgeGap + side / 2),
                              turn: winds ? SuccessMorph.collapseTurn : 0,
                              turnDuration: SuccessMorph.gatherDuration,
                              turnCurve: SuccessMorph.collapseCurve,
                              library: library) {
                pendingTexts(title: lastPendingTitle)
                    // Its own height: the overlay offers what is left under the badge.
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.top, side + badgeGap)
            .transition(.identity)
        }
    }

    @ViewBuilder
    private var texts: some View {
        switch outcome {
        case nil:
            pendingTexts(title: pendingTitle)
            .transition(SuccessMorph.pendingTexts(reduceMotion: reduceMotion, ghosted: Suction.usesShader))
        case .success:
            Text(kind == .signData ? "Data signed" : "Transaction sent")
                .font(.title3.weight(.bold))
                .transition(SuccessMorph.resultTitle(reduceMotion: reduceMotion))
        case .declined:
            // Neutral: the user changed their own mind.
            Text("Declined in wallet")
                .font(.title3.weight(.bold))
                .transition(SuccessMorph.resultTitle(reduceMotion: reduceMotion, returnsUnderBadge: true))
        case .networkProblem:
            // The only outcome with a retry.
            VStack(spacing: 0) {
                Text("Connection lost")
                    .font(.title3.weight(.bold))
                failureMessage
                HStack(spacing: 12) {
                    Button("Close") { onClose() }
                        .tcSecondaryButtonStyle()
                    Button("Retry") { onRetry() }
                        .tcProminentButtonStyle()
                }
                .padding(.top, Self.buttonsGap)
            }
            .transition(SuccessMorph.resultTitle(reduceMotion: reduceMotion, returnsUnderBadge: true))
        case .walletError:
            // The wallet got the request and refused to carry it out. The only
            // button is Close: a retry would send the very same request into
            // the very same refusal.
            VStack(spacing: 0) {
                Text("Wallet couldn't complete it")
                    .font(.title3.weight(.bold))
                    .multilineTextAlignment(.center)
                failureMessage
                Button("Close") { onClose() }
                    .tcSecondaryButtonStyle()
                    .padding(.top, Self.buttonsGap)
            }
            .transition(SuccessMorph.resultTitle(reduceMotion: reduceMotion, returnsUnderBadge: true))
        }
    }

    /// A wallet may send an error with no message at all (ErrorBody.message is
    /// optional on the wire) — an empty caption would just push the button down.
    @ViewBuilder
    private var failureMessage: some View {
        if !message.isEmpty {
            Text(message)
                .font(.caption)
                .tcSecondaryText()
                .lineLimit(2)
                .multilineTextAlignment(.center)
                .padding(.top, 4)
                .padding(.horizontal, 32)
        }
    }

    private static let buttonsGap: CGFloat = 16

    private var status: WalletStatusIconStatus {
        switch outcome {
        case nil: return .waiting
        case .success: return .success
        case .declined: return .declined
        case .walletError: return .walletError
        case .networkProblem: return .networkProblem
        }
    }

    /// The plain way to show an outcome: its badge fades in at its place, a
    /// new view for each outcome, and nothing travels. The waiting icon stays
    /// under it, hidden, so its picture is loaded once and is there at once
    /// on a retry.
    @ViewBuilder
    private var plainBadge: some View {
        badge(.waiting)
            .opacity(outcome == nil ? 1 : 0)
            .animation(outcome == nil ? .easeOut(duration: SuccessMorph.reducedFadeDuration) : nil,
                       value: outcome == nil)
        if let outcome {
            // A result is a filled circle: it needs no picture under it.
            WalletStatusIcon(status: status, round: true) { Color.clear }
                .id(outcome)
                .transition(SuccessMorph.reducedBadge)
        }
    }

    /// One view from pending to an outcome and back, so the icon itself
    /// travels and changes.
    @ViewBuilder
    private func badge(_ status: WalletStatusIconStatus) -> some View {
        // The connected wallet's icon in the ring of the picker's wait screen;
        // the spinner for a wallet the list does not know.
        if let wallet {
            WalletStatusIcon(status: status, round: isRound) {
                AsyncImage(url: wallet.image) { image in
                    image.resizable().aspectRatio(contentMode: .fit)
                } placeholder: {
                    TCSpinner(size: 14)
                }
            }
            .transition(.opacity)
        } else {
            SpinnerStatusBadge(status: status)
                .transition(.opacity)
        }
    }

    /// The badge is a circle for Telegram's round icon and for the spinner.
    private var isRound: Bool {
        guard let wallet else { return true }
        return wallet.appName == WalletPickerHomeLayout.telegramAppName
    }

    /// A failure has a message and buttons under its title, so its badge
    /// stands closer to them: the sheet is 360pt whatever it shows.
    private var badgeGap: CGFloat {
        switch outcome {
        case nil: return wallet == nil ? 24 : 16
        case .success, .declined: return 16
        case .walletError, .networkProblem: return 10
        }
    }

    private var pendingTitle: String {
        let wallet = walletName ?? "your wallet"
        return kind == .signData
            ? "Confirm the request\nin \(wallet)"
            : "Confirm the transaction\nin \(wallet)"
    }
}

/// The spinner of a wallet the list does not know, and the round badge it
/// becomes on an outcome: the spinner fades as a ring of its size closes round
/// it and grows into the badge, which fills under its white glyph.
private struct SpinnerStatusBadge: View {
    var status: WalletStatusIconStatus

    private static let spinnerSize: CGFloat = 44

    var body: some View {
        let isResult = status.isResult
        let side = isResult ? WalletStatusIconMetrics.boxSize : Self.spinnerSize
        ZStack {
            TCSpinner(size: Self.spinnerSize)
                .opacity(isResult ? 0 : 1)
            WalletStatusIcon(status: status, round: true) { Color.clear }
                .scaleEffect(isResult ? 1 : Self.spinnerSize / WalletStatusIconMetrics.boxSize)
                .opacity(isResult ? 1 : 0)
        }
        .frame(width: side, height: side)
    }
}

/// Result haptics; a no-op where UIKit is unavailable.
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
