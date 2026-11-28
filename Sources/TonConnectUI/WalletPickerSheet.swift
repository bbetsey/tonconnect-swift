import SwiftUI
import TonConnectCore
#if canImport(UIKit)
import UIKit
#elseif canImport(AppKit)
import AppKit
#endif

/// Wallet-picker bottom sheet (v3 design after the current @tonconnect/ui):
/// home → allWallets / wallet / qr, and home → homeQR. The screen is a single
/// enum, switched without animations. Selecting a wallet opens it through
/// connect(); the only link the sheet opens itself is the QR screens' "Open Link".
public struct WalletPickerSheet: View {

    /// Current sheet screen. fromAll — where we came from (for the detent and back navigation).
    private enum Screen: Equatable {
        case home
        case allWallets
        case wallet(WalletsListEntry, fromAll: Bool)
        case qr(WalletsListEntry, fromAll: Bool)
        case homeQR
    }

    @ObservedObject var tonConnect: TonConnect
    @StateObject private var loader = WalletsListLoader()
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL

    @State private var screen: Screen = .home
    @State private var connectionFailed = false
    @State private var connectionDeclined = false
    @State private var connectTask: Task<Void, Never>?
    @State private var detent: PresentationDetent = .medium
    /// Height the home screen asks for (header + content + footer), measured
    /// live. Zero until the first layout; `.medium` stands in until then.
    @State private var homeHeight: CGFloat = 0
    /// Height the compact QR screen on show asks for, measured the same way.
    /// Zero until a QR screen is first laid out; the home height stands in.
    @State private var qrHeight: CGFloat = 0
    /// The sheet's width and the part of it the bottom safe area covers: the QR
    /// card's side comes from the first, the inset under footerless screens
    /// from the second.
    @State private var sheetMetrics = SheetMetrics()
    /// Whether "Copy Link" reads "Copied" right now, and the task that turns it back.
    @State private var isLinkCopied = false
    @State private var copiedResetTask: Task<Void, Never>?
    /// The loaded wallets with rank ties shuffled: drawn when the sheet appears
    /// and when the loader publishes a different list, never on re-render, so
    /// tiles stay where they are while the sheet is open.
    @State private var shuffledWallets: [WalletsListEntry] = []
    /// The loader's list `shuffledWallets` was drawn from.
    @State private var shuffledFrom: [WalletsListEntry] = []

    /// Whether a foldable wallets row is unfolded. Folded again on every appearance.
    @State private var isRowUnfolded = false

    /// The home screen's options: Gram Wallet's own button, the foldable row.
    private let preferences: WalletPickerPreferences

    /// Present this yourself only if you are not using ``TonConnectButton``,
    /// which opens the picker on its own.
    ///
    /// - Parameters:
    ///   - tonConnect: The facade the picker connects through.
    ///   - preferences: Options for the home screen; the defaults give the
    ///     standard one.
    public init(tonConnect: TonConnect, preferences: WalletPickerPreferences = WalletPickerPreferences()) {
        self.tonConnect = tonConnect
        self.preferences = preferences
    }

    public var body: some View {
        VStack(spacing: 0) {
            header
                .measureHeight()
            Group {
                switch screen {
                case .home:
                    if loader.wallets.isEmpty { emptyStateView } else { homeView }
                case .allWallets:
                    gridView
                case .wallet(let wallet, let fromAll):
                    walletScreen(wallet, fromAll: fromAll)
                case .qr(let wallet, _):
                    qrScreen(wallet)
                case .homeQR:
                    universalQRScreen
                }
            }
            .measureHeight()
            Spacer(minLength: 0)
            footer
                .measureHeight()
        }
        .background(GeometryReader { proxy in
            Color.clear.preference(key: SheetMetricsKey.self,
                                   value: SheetMetrics(width: proxy.size.width,
                                                       bottomSafeArea: proxy.safeAreaInsets.bottom))
        })
        .onPreferenceChange(SheetMetricsKey.self) { metrics in
            if metrics != sheetMetrics { sheetMetrics = metrics }
        }
        .onPreferenceChange(ContentHeightKey.self) { height in
            // The screens that hug their content size the compact detent: home,
            // and the QR screens shown from it. The grid fills `.large`; the
            // wallet screen stretches to whatever it is given and keeps home's.
            guard height > 0 else { return }
            if screen == .home {
                if height != homeHeight { homeHeight = height }
            } else if isCompactQRScreen {
                if height != qrHeight { qrHeight = height }
            }
        }
        .presentationDetents([compactDetent, .large], selection: $detent)
        .presentationDragIndicator(.hidden)
        .onChange(of: detent) { newDetent in
            if newDetent != detentTarget { detent = detentTarget }
        }
        // the set changed under the selection
        .onChange(of: homeHeight) { _ in detent = detentTarget }
        .onChange(of: qrHeight) { _ in detent = detentTarget }
        .ignoresSafeArea()
        .onAppear {
            loader.load() // lazily, on open; publishes the local list synchronously
            reshuffleWallets() // a fresh draw per appearance, even for an unchanged list
            isRowUnfolded = false // a foldable row starts folded on every appearance
        }
        .onChange(of: loader.wallets) { wallets in
            // A different list swapped in (the network one): draw again. The list
            // onAppear just drew from is skipped, so one appearance draws once.
            if wallets != shuffledFrom { reshuffleWallets() }
        }
        .onChange(of: tonConnect.isConnected) { connected in
            if connected { dismiss() } // success — same as the original
        }
        .onDisappear { connectTask?.cancel() }
    }

    /// The compact detent: as tall as the screen on show needs, once measured —
    /// a QR screen its own height (the code, caption and buttons), every other
    /// screen the home height. Upstream's sheet hugs its content; a fixed
    /// half-screen `.medium` clipped the wallets row the moment the Gram Wallet
    /// button joined the home screen.
    private var compactDetent: PresentationDetent {
        let height = isCompactQRScreen && qrHeight > 0 ? qrHeight : homeHeight
        return height > 0 ? .height(height) : .medium
    }

    /// A QR screen shown in the compact detent (not one reached from All Wallets).
    private var isCompactQRScreen: Bool {
        switch screen {
        case .homeQR, .qr(_, fromAll: false): return true
        default: return false
        }
    }

    /// The "legitimate" detent: home and its QR are compact, the rest inherit their origin.
    private var detentTarget: PresentationDetent {
        switch screen {
        case .home: return compactDetent
        case .wallet(_, let fromAll): return fromAll ? .large : compactDetent
        case .allWallets: return .large
        case .qr(_, let fromAll): return fromAll ? .large : compactDetent
        case .homeQR: return compactDetent
        }
    }

    private func reshuffleWallets() {
        shuffledFrom = loader.wallets
        shuffledWallets = WalletsListEntry.shufflingRankTies(loader.wallets)
    }

    private var layout: WalletPickerHomeLayout {
        WalletPickerHomeLayout(wallets: shuffledWallets,
                               showsSecondaryButton: preferences.withSecondaryButton,
                               isCompact: preferences.isCompact)
    }

    private func show(_ newScreen: Screen) {
        screen = newScreen
        detent = detentTarget
        copiedResetTask?.cancel() // "Copied" belongs to the QR screen it was tapped on
        isLinkCopied = false
    }

    // MARK: - header (circle buttons; title and subtitle depend on the screen)

    /// Strings follow upstream's en.json (`walletModal.*`, `common.*`), 6.0.0.
    private var headerTitle: String {
        switch screen {
        case .home: return layout.title
        case .allWallets: return "Wallets"
        case .wallet(let wallet, _): return wallet.displayName
        case .qr(let wallet, _): return wallet.displayName
        case .homeQR: return "Connect your TON wallet"
        }
    }

    private var header: some View {
        VStack(spacing: showsDiamond ? 4 : 12) {
            ZStack(alignment: .top) {
                if screen != .home {
                    Text(headerTitle)
                        .font(.title3.weight(.bold))
                        .lineLimit(1)
                        .padding(.horizontal, 56) // keep clear of the side circle buttons
                        .frame(minHeight: 32) // centred on the circle buttons
                }
                if showsDiamond {
                    // Between the circle buttons, its top level with theirs
                    // (upstream `TelegramDiamondStyled`, a static drop shadow:
                    // 0 8px 28px rgba(40, 120, 255, 0.45)).
                    DiamondView(size: Self.diamondSize)
                        .shadow(color: Color(red: 40 / 255, green: 120 / 255, blue: 1).opacity(0.45),
                                radius: 14, y: 8)
                }
                HStack {
                    if screen == .home {
                        headerIconButton("qrcode") { startUniversalQR() }
                    } else {
                        headerIconButton("chevron.left") { goBack() }
                    }
                    Spacer()
                    headerIconButton("xmark") { dismiss() }
                }
            }
            if screen == .home {
                Text(headerTitle)
                    .font(.title3.weight(.bold))
            }
        }
        .padding(.top, 16)
        .padding(.horizontal, 16)
    }

    /// The diamond's side above the home title (upstream `DIAMOND_SIZE`).
    private static let diamondSize: CGFloat = 120

    /// Upstream shows the diamond on the home screen only when it leads with
    /// the Telegram button.
    private var showsDiamond: Bool {
        screen == .home && !loader.wallets.isEmpty && layout.primaryWallet != nil
    }

    /// Header circle button (original's style): an icon on a gray circle.
    private func headerIconButton(_ systemName: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.body.weight(.regular))
                .foregroundStyle(.secondary)
                .frame(width: 32, height: 32)
                .tcCircleGlassBackground()
        }
        .buttonStyle(.plain)
    }

    /// Back: from the wallet/QR screen — cancel the connection attempt and return whence we came.
    private func goBack() {
        switch screen {
        case .wallet(_, let fromAll):
            connectTask?.cancel()
            connectionFailed = false
            connectionDeclined = false
            show(fromAll ? .allWallets : .home)
        case .allWallets:
            show(.home)
        case .home:
            break
        case .qr(let wallet, let fromAll):
            show(.wallet(wallet, fromAll: fromAll))
        case .homeQR:
            connectTask?.cancel()
            show(.home)
        }
    }

    // MARK: - home: CTA + optional promoted wallet + "Or choose another app:" (or the compact
    // "Other wallets" toggle) + row + folder

    private var homeView: some View {
        let layout = self.layout
        return VStack(spacing: 20) {
            if let telegram = layout.primaryWallet {
                // Upstream `ConnectButton`: a pill at least 54pt tall, the
                // glyph inline before the 17pt semibold label, centred as one.
                Button { select(telegram) } label: {
                    HStack(spacing: 8) {
                        Image("TelegramGlyph", bundle: .module)
                            .resizable()
                            .scaledToFit()
                            .frame(width: 19, height: 15)
                            .foregroundStyle(.white)
                            .accessibilityHidden(true)
                        Text("Connect Telegram").font(.headline)
                    }
                    .frame(maxWidth: .infinity, minHeight: Self.connectButtonMinHeight)
                    .padding(.horizontal, 8)
                }
                .tcProminentButtonStyle(shape: .capsule)
            }
            if let gram = layout.secondaryWallet {
                Button { select(gram) } label: {
                    HStack(spacing: 8) {
                        walletIcon(gram, size: 24)
                        Text(gram.displayName).font(.headline)
                    }
                    .foregroundStyle(.primary)
                    .frame(maxWidth: .infinity, minHeight: Self.connectButtonMinHeight)
                    .padding(.horizontal, 8)
                }
                .tcPromotedWalletButtonStyle(transparent: gram.ui?.isButtonTransparent == true,
                                             shape: .capsule)
            }
            if layout.isRowFoldable {
                otherWalletsToggle(layout.toggleWallets)
            }
            if layout.showsRowLabel {
                Text(layout.rowLabel)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            if !layout.isRowFoldable || isRowUnfolded {
                walletsRow(layout)
            }
        }
        .padding(.horizontal, 24)
        .padding(.top, 24)
    }

    /// The full-width buttons' minimum label height. The button styles pad the
    /// label by about 5pt above and below on iOS 26, so the buttons come out at
    /// upstream `ConnectButtonStyled`'s `min-height: 54px`. A minimum, so
    /// enlarged text can still grow them.
    private static let connectButtonMinHeight: CGFloat = 44

    /// Compact mode's "Other wallets" toggle (upstream `OtherWalletsToggleStyled`):
    /// folded, a stack of the row's first icons, the label and a chevron down;
    /// unfolded, the icons step aside and the chevron points up. The sheet's
    /// height follows the row through the measured home height.
    private func otherWalletsToggle(_ thumbnails: [WalletsListEntry]) -> some View {
        Button { isRowUnfolded.toggle() } label: {
            HStack(spacing: 6) {
                if !isRowUnfolded && !thumbnails.isEmpty {
                    toggleThumbnailStack(thumbnails)
                }
                Text("Other wallets")
                    .font(.subheadline.weight(.medium))
                Image(systemName: isRowUnfolded ? "chevron.up" : "chevron.down")
                    .font(.caption2.weight(.semibold))
            }
            .foregroundStyle(.primary)
            .frame(minHeight: 32)
            .padding(.horizontal, 4)
        }
        .tcSecondaryButtonStyle()
        .accessibilityValue(isRowUnfolded ? "Expanded" : "Collapsed")
    }

    /// The first icon in front, the next ones tucked behind it in row order,
    /// each 2pt smaller (20, 18, 16) and ringed so it stands clear of the one
    /// it covers (upstream `ToggleWalletsStyled`, `ToggleWalletImageStyled`).
    private func toggleThumbnailStack(_ thumbnails: [WalletsListEntry]) -> some View {
        HStack(spacing: -10) {
            ForEach(Array(thumbnails.enumerated()), id: \.element.id) { index, wallet in
                let size = CGFloat(20 - 2 * index)
                walletIcon(wallet, size: size)
                    .padding(2)
                    .background(.background, in: RoundedRectangle(cornerRadius: (size * 0.3).rounded() + 2))
                    .zIndex(Double(thumbnails.count - index))
            }
        }
        .accessibilityHidden(true)
    }

    /// The first wallets and the folder when there are more than fit, otherwise
    /// every wallet: spread across the width, or scrolling when they do not fit.
    @ViewBuilder
    private func walletsRow(_ layout: WalletPickerHomeLayout) -> some View {
        if layout.showsViewAllTile {
            HStack(alignment: .top, spacing: 0) {
                ForEach(layout.rowWallets) { wallet in
                    walletCell(wallet, iconSize: 64)
                    Spacer(minLength: 8)
                }
                viewAllTile(layout.collageWallets)
            }
        } else {
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .top, spacing: 8) {
                    ForEach(layout.rowWallets) { wallet in
                        walletCell(wallet, iconSize: 64).frame(maxWidth: .infinity)
                    }
                }
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(alignment: .top, spacing: 16) {
                        ForEach(layout.rowWallets) { wallet in
                            walletCell(wallet, iconSize: 64)
                        }
                    }
                }
            }
        }
    }

    /// An iOS-style "folder": a 2×2 collage of the next wallets' thumbnails.
    private func viewAllTile(_ collageWallets: [WalletsListEntry]) -> some View {
        Button { show(.allWallets) } label: {
            VStack(spacing: 4) {
                VStack(spacing: 5) {
                    HStack(spacing: 5) {
                        collageIcon(collageWallets, 0); collageIcon(collageWallets, 1)
                    }
                    HStack(spacing: 5) {
                        collageIcon(collageWallets, 2); collageIcon(collageWallets, 3)
                    }
                }
                .padding(8)
                .frame(width: 64, height: 64)
                .background(.quaternary, in: RoundedRectangle(cornerRadius: 16))
                Text("View all\nwallets")
                    .font(.caption)
                    .multilineTextAlignment(.center)
                    .lineLimit(2)
            }
            .frame(minHeight: 44)
        }
        .buttonStyle(.plain)
    }

    @ViewBuilder
    private func collageIcon(_ collageWallets: [WalletsListEntry], _ index: Int) -> some View {
        if index < collageWallets.count {
            walletIcon(collageWallets[index], size: 20)
        } else {
            RoundedRectangle(cornerRadius: 8).fill(.quaternary).frame(width: 20, height: 20)
        }
    }

    // MARK: - full grid

    private var gridView: some View {
        ScrollView {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 84))], spacing: 16) {
                ForEach(layout.gridWallets) { wallet in
                    // Upstream `WalletLabeledItem` draws Telegram's icon round.
                    walletCell(wallet, iconSize: 64, round: isTelegram(wallet))
                }
            }
            .padding(16)
        }
    }

    // MARK: - shared wallet cell

    private func walletCell(_ wallet: WalletsListEntry, iconSize: CGFloat, round: Bool = false) -> some View {
        Button { select(wallet) } label: {
            VStack(spacing: 4) {
                walletIcon(wallet, size: iconSize, round: round)
                Text(wallet.displayName).font(.caption).lineLimit(1)
            }
            .frame(minHeight: 44)
        }
        .buttonStyle(.plain)
    }

    /// A wallet's icon: a rounded square, or a circle where upstream draws it round.
    @ViewBuilder
    private func walletIcon(_ wallet: WalletsListEntry, size: CGFloat, round: Bool = false) -> some View {
        let image = walletImage(wallet).frame(width: size, height: size)
        if round {
            image.clipShape(Circle())
        } else {
            image.clipShape(RoundedRectangle(cornerRadius: (size * 0.24).rounded()))
        }
    }

    /// The icon's image, unclipped, with a spinner while it loads.
    private func walletImage(_ wallet: WalletsListEntry) -> some View {
        AsyncImage(url: wallet.image) { image in
            image.resizable().aspectRatio(contentMode: .fit)
        } placeholder: {
            TCSpinner(size: 14)
        }
    }

    /// The built-in Telegram wallet, whose icon upstream draws round in some places.
    private func isTelegram(_ wallet: WalletsListEntry) -> Bool {
        wallet.appName == WalletPickerHomeLayout.telegramAppName
    }

    // MARK: - select (facade only)

    private func select(_ wallet: WalletsListEntry) {
        guard let source = wallet.makeConnectionSource() else { return }
        if case .wallet = screen {} else {
            show(.wallet(wallet, fromAll: screen == .allWallets))
        }
        connectionFailed = false
        connectionDeclined = false
        connectTask = Task {
            do {
                try await tonConnect.connect(source: source,
                                              items: [.tonAddress(network: nil),
                                                      .tonProof(payload: "tcui-\(UUID().uuidString)")])
            } catch {
                // Stay on the wallet screen. Upstream says "declined" for every
                // failure; we keep that word for the wallet's own refusal and say
                // "failed" when the wallet never got to answer.
                if case TonConnectError.walletDeclined = error { connectionDeclined = true }
                connectionFailed = true
            }
        }
    }

    // MARK: - wallet screen

    private func walletScreen(_ wallet: WalletsListEntry, fromAll: Bool) -> some View {
        VStack(spacing: 24) {
            Spacer()
            // Upstream `WalletStatusIconStyled`: waiting, or error once the attempt failed.
            WalletStatusIcon(status: connectionFailed ? .error : .waiting, round: isTelegram(wallet)) {
                walletImage(wallet)
            }
            .padding(.top, 24)
            Text(connectionFailed
                 ? (connectionDeclined ? "Connection declined" : "Connection failed")
                 : "Continue in \(wallet.displayName)…")
                .font(.body)
                .foregroundStyle(connectionFailed ? .primary : .secondary)
            HStack(spacing: 12) {
                Button { select(wallet) } label: {
                    Label("Retry", systemImage: "arrow.clockwise")
                        .foregroundStyle(.primary)
                }
                .tcSecondaryButtonStyle()
                if tonConnect.connectLink != nil {
                    Button { show(.qr(wallet, fromAll: fromAll)) } label: {
                        Label("Show QR Code", systemImage: "qrcode")
                            .foregroundStyle(.primary)
                    }
                    .tcSecondaryButtonStyle()
                }
            }
            Spacer()
        }
        .padding(.horizontal, 16)
    }

    // MARK: - degraded empty state

    private var emptyStateView: some View {
        VStack(spacing: 8) {
            Text("No wallets available").font(.headline)
            Text("Check your connection and try again").font(.body)
            Button("Try Again") { loader.load() }
                .tint(Color.accentColor)
        }
        .padding(.top, 24)
    }

    // MARK: - QR (the link lives while a connection attempt is in flight)

    /// Universal QR (the left button on home): one QR for any wallet on any
    /// device — we gather every sse bridge of the list.
    private func startUniversalQR() {
        let wallets = loader.wallets
        guard !WalletsListEntry.sseBridgeURLs(of: wallets).isEmpty else { return }
        show(.homeQR)
        connectTask = Task {
            try? await tonConnect.connectWithQR(wallets: wallets,
                                                items: [.tonAddress(network: nil),
                                                        .tonProof(payload: "tcui-\(UUID().uuidString)")])
        }
    }

    /// Both QR screens, top to bottom as upstream 6.0.0: the title (in the
    /// header), the code, what to do with it, then Open Link and Copy Link.
    private var universalQRScreen: some View {
        qrLayout(caption: "Scan with your mobile wallet") {
            // Upstream `QrDiamond`: the diamond over a cleared middle of the
            // code, its 75pt box larger than the 60pt cleared square. White on
            // the white card, the square clears the modules without showing.
            DiamondView(size: 75)
                .background(Color.white.frame(width: 60, height: 60))
        }
    }

    private func qrScreen(_ wallet: WalletsListEntry) -> some View {
        qrLayout(caption: "Scan the QR code with your phone’s or \(wallet.displayName)’s camera") {
            walletIcon(wallet, size: 52)
                .padding(4)
                .background(.white, in: RoundedRectangle(cornerRadius: 16))
        }
    }

    /// Every part has a definite height (the card is a square of the sheet's
    /// width, the caption wraps at its ideal height), so the measured height is
    /// what the screen needs whatever detent it is first laid out in.
    private func qrLayout(caption: String, @ViewBuilder logo: () -> some View) -> some View {
        VStack(spacing: 0) {
            qrCard(overlay: logo)
            Text(caption)
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 32)
                .padding(.top, 14)
            qrLinkButtons
                .padding(.top, 32)
        }
        .padding(.top, 20)
        .padding(.bottom, 16)
        .fixedSize(horizontal: false, vertical: true)
    }

    /// The side of the QR card: the sheet's width less the 24pt margins.
    private var qrCardSide: CGFloat {
        max(sheetMetrics.width - 2 * 24, 0)
    }

    /// A white near-full-width QR card; the overlay is a centered logo
    /// (a QR with correctionLevel H survives its center being covered).
    private func qrCard(@ViewBuilder overlay: () -> some View) -> some View {
        ZStack {
            if let link = tonConnect.connectLink {
                QRCodeView(url: link)
            } else {
                TCSpinner(size: 32)
            }
            overlay()
        }
        .padding(20)
        .frame(width: qrCardSide, height: qrCardSide)
        .background(.white, in: RoundedRectangle(cornerRadius: 24))
    }

    /// Open Link and Copy Link (upstream `ButtonsWrapper`), both on the link the
    /// QR encodes; disabled until the connect attempt has published it.
    private var qrLinkButtons: some View {
        let link = tonConnect.connectLink
        return HStack(spacing: 10) {
            Button { if let link { openConnectLink(link) } } label: {
                Text("Open Link")
                    .font(.body.weight(.medium))
                    .foregroundStyle(.primary)
                    .frame(maxWidth: .infinity)
            }
            .tcSecondaryButtonStyle()
            Button { if let link { copyConnectLink(link) } } label: {
                Text(isLinkCopied ? "Copied" : "Copy Link")
                    .font(.body.weight(.medium))
                    .foregroundStyle(.primary)
                    .frame(maxWidth: .infinity)
            }
            .tcSecondaryButtonStyle()
        }
        .controlSize(.large)
        .disabled(link == nil)
        .padding(.horizontal, 24)
    }

    /// Opens the link the QR shows in this attempt, with the return strategy
    /// added the way the engines add it when connect() opens a wallet — the
    /// attempt keeps waiting, nothing is restarted.
    private func openConnectLink(_ link: URL) {
        openWalletLink(WalletLink.appendingReturnStrategy(tonConnect.returnStrategy.queryValue, to: link),
                       fallback: openURL)
    }

    /// Copies the link as the QR encodes it and reads "Copied" for 1.5s, as
    /// upstream's `onCopy` does; a second tap starts the 1.5s over.
    private func copyConnectLink(_ link: URL) {
        #if canImport(UIKit)
        UIPasteboard.general.string = link.absoluteString
        #elseif canImport(AppKit)
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(link.absoluteString, forType: .string)
        #endif
        copiedResetTask?.cancel()
        isLinkCopied = true
        copiedResetTask = Task {
            try? await Task.sleep(for: .milliseconds(1500))
            guard !Task.isCancelled else { return }
            isLinkCopied = false
        }
    }

    // MARK: - footer: the wallet row with Get on the wallet/QR screen, otherwise a bottom inset

    @ViewBuilder
    private var footer: some View {
        switch screen {
        case .wallet(let wallet, _), .qr(let wallet, _):
            VStack(spacing: 0) {
                Divider()
                walletFooter(wallet)
            }
            .padding(.bottom, 16)
            .background(footerBackground)
        default:
            // The sheet ignores the safe area, so a screen with no footer keeps
            // its content clear of the bottom edge and the home indicator here.
            Color.clear
                .frame(height: sheetMetrics.bottomSafeArea + 16)
        }
    }

    private var footerBackground: Color {
        #if canImport(UIKit)
        Color(uiColor: .systemGray5)
        #else
        Color(nsColor: .windowBackgroundColor)
        #endif
    }

    private func walletFooter(_ wallet: WalletsListEntry) -> some View {
        HStack(spacing: 12) {
            walletIcon(wallet, size: 36)
            Text(wallet.displayName).font(.body.weight(.semibold))
            Spacer()
            if let about = wallet.aboutURL {
                Link("Get", destination: about)
                    .font(.callout.weight(.bold))
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
    }
}

/// The sheet's width and how much of its bottom the safe area covers (the home
/// indicator; zero where there is none).
private struct SheetMetrics: Equatable {
    var width: CGFloat = 0
    var bottomSafeArea: CGFloat = 0
}

/// One view reports the metrics, but `reduce` also sees the default value of
/// every subtree that reports nothing, and those can come after the real one:
/// plain `value = nextValue()` let a zero overwrite the sheet's width. With a
/// single reporter the largest value is the real one.
private struct SheetMetricsKey: PreferenceKey {
    static let defaultValue = SheetMetrics()
    static func reduce(value: inout SheetMetrics, nextValue: () -> SheetMetrics) {
        let next = nextValue()
        value = SheetMetrics(width: max(value.width, next.width),
                             bottomSafeArea: max(value.bottomSafeArea, next.bottomSafeArea))
    }
}

/// Sum of the measured heights of the sheet's three bands (header, screen,
/// footer) — what the compact detent should be when the screen hugs its content.
private struct ContentHeightKey: PreferenceKey {
    static let defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value += nextValue() }
}

private extension View {
    func measureHeight() -> some View {
        background(GeometryReader { proxy in
            Color.clear.preference(key: ContentHeightKey.self, value: proxy.size.height)
        })
    }
}
