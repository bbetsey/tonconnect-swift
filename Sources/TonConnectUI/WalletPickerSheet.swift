import SwiftUI
import TonConnectCore

/// Wallet-picker bottom sheet (v3 design after the current @tonconnect/ui):
/// home → allWallets / wallet / help / qr. The screen is a single enum, switched without animations.
/// No UIApplication.open here — opening the wallet is encapsulated in connect().
public struct WalletPickerSheet: View {

    /// Current sheet screen. fromAll — where we came from (for the detent and back navigation).
    private enum Screen: Equatable {
        case home
        case allWallets
        case wallet(WalletsListEntry, fromAll: Bool)
        case help
        case qr(WalletsListEntry, fromAll: Bool)
        case homeQR
    }

    @ObservedObject var tonConnect: TonConnect
    @StateObject private var loader = WalletsListLoader()
    @Environment(\.dismiss) private var dismiss

    @State private var screen: Screen = .home
    @State private var connectionFailed = false
    @State private var connectionDeclined = false
    @State private var connectTask: Task<Void, Never>?
    @State private var detent: PresentationDetent = .medium
    /// Height the home screen asks for (header + content + footer), measured
    /// live. Zero until the first layout; `.medium` stands in until then.
    @State private var homeHeight: CGFloat = 0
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
                case .help:
                    helpView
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
        .onPreferenceChange(ContentHeightKey.self) { height in
            // Only the home screen sizes the compact detent: the other screens
            // either fill it (grid, help) or fit inside it (wallet, QR).
            guard screen == .home, height > 0, height != homeHeight else { return }
            homeHeight = height
        }
        .presentationDetents([compactDetent, .large], selection: $detent)
        .presentationDragIndicator(.hidden)
        .onChange(of: detent) { newDetent in
            if newDetent != detentTarget { detent = detentTarget }
        }
        .onChange(of: homeHeight) { _ in detent = detentTarget } // the set changed under the selection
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

    /// The compact detent: as tall as the home screen needs, once measured.
    /// Upstream's sheet hugs its content; a fixed half-screen `.medium` clipped
    /// the wallets row the moment the Gram Wallet button joined the home screen.
    private var compactDetent: PresentationDetent {
        homeHeight > 0 ? .height(homeHeight) : .medium
    }

    /// The "legitimate" detent: home and its QR are compact, the rest inherit their origin.
    private var detentTarget: PresentationDetent {
        switch screen {
        case .home: return compactDetent
        case .wallet(_, let fromAll): return fromAll ? .large : compactDetent
        case .allWallets, .help: return .large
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
    }

    // MARK: - header (circle buttons; title and subtitle depend on the screen)

    /// Strings follow upstream's en.json (`walletModal.*`, `common.*`), 5.0.1.
    private var headerTitle: String {
        switch screen {
        case .home: return layout.title
        case .allWallets: return "Wallets"
        case .wallet(let wallet, _): return wallet.displayName
        case .help: return "What is a wallet"
        case .qr(let wallet, _): return wallet.displayName
        case .homeQR: return "Connect your TON wallet"
        }
    }

    private var header: some View {
        VStack(spacing: 12) {
            ZStack {
                if screen != .home {
                    Text(headerTitle)
                        .font(.title3.weight(.bold))
                        .lineLimit(1)
                        .padding(.horizontal, 56) // keep clear of the side circle buttons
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
        case .allWallets, .help:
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
                Button { select(telegram) } label: {
                    HStack {
                        Image("AtWalletGlyph", bundle: .module)
                            .resizable()
                            .scaledToFit()
                            .frame(width: 26, height: 26)
                            .foregroundStyle(.white)
                        Spacer()
                        Text("Connect Telegram").font(.headline)
                        Spacer()
                        Image("TelegramPlane", bundle: .module)
                            .resizable()
                            .scaledToFit()
                            .frame(width: 26, height: 26)
                            .cornerRadius(6)
                    }
                    .frame(maxWidth: .infinity, minHeight: 50)
                    .padding(.horizontal, 8)
                }
                .tcProminentButtonStyle(shape: .roundedRectangle(radius: 16))
            }
            if let gram = layout.secondaryWallet {
                Button { select(gram) } label: {
                    HStack(spacing: 8) {
                        walletIcon(gram, size: 24)
                        Text(gram.displayName).font(.headline)
                    }
                    .foregroundStyle(.primary)
                    .frame(maxWidth: .infinity, minHeight: 50)
                    .padding(.horizontal, 8)
                }
                .tcPromotedWalletButtonStyle(transparent: gram.ui?.isButtonTransparent == true,
                                             shape: .roundedRectangle(radius: 16))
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
                    walletCell(wallet, iconSize: 64)
                }
            }
            .padding(16)
        }
    }

    // MARK: - shared wallet cell

    private func walletCell(_ wallet: WalletsListEntry, iconSize: CGFloat) -> some View {
        Button { select(wallet) } label: {
            VStack(spacing: 4) {
                walletIcon(wallet, size: iconSize)
                Text(wallet.displayName).font(.caption).lineLimit(1)
            }
            .frame(minHeight: 44)
        }
        .buttonStyle(.plain)
    }

    private func walletIcon(_ wallet: WalletsListEntry, size: CGFloat) -> some View {
        AsyncImage(url: wallet.image) { image in
            image.resizable().aspectRatio(contentMode: .fit)
        } placeholder: {
            TCSpinner(size: 14)
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: (size * 0.24).rounded()))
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
            TCSpinner(size: 40)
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

    // MARK: - help "What is a wallet" (via the "?" button)

    private var helpView: some View {
        ScrollView {
            VStack(spacing: 32) {
                Spacer()
                helpSection(icon: "lock",
                            title: "Secure digital assets storage",
                            text: "A wallet protects and manages your digital assets including TON, tokens and collectables.")
                helpSection(icon: "person.crop.circle",
                            title: "Control your Web3 identity",
                            text: "Manage your digital identity and access decentralized applications with ease. Maintain control over your data and engage securely in the blockchain ecosystem.")
                helpSection(icon: "arrow.left.arrow.right",
                            title: "Effortless crypto transactions",
                            text: "Easily send, receive, monitor your cryptocurrencies. Streamline your operations with decentralized applications.")
                Button { show(.allWallets) } label: {
                    HStack(spacing: 8) {
                        Text("Get a Wallet").font(.headline)
                        Image("WalletGlyph", bundle: .module)
                            .resizable()
                            .scaledToFit()
                            .frame(width: 17, height: 16)
                    }
                    .foregroundStyle(.primary)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 6)
                }
                .tcSecondaryButtonStyle()
                Spacer()
            }
            .padding(.horizontal, 36)
        }
    }

    private func helpSection(icon: String, title: String, text: String) -> some View {
        VStack(spacing: 16) {
            Image(systemName: icon)
                .font(.system(size: 42))
                .foregroundStyle(.secondary)
            VStack(spacing: 8) {
                Text(title).font(.headline)
                Text(text)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }
        }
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

    /// Upstream puts the caption above the QR on both QR screens ("the QR code
    /// below"), so the caption leads here too.
    private var universalQRScreen: some View {
        VStack(spacing: 20) {
            qrCaption("Scan with your mobile wallet")
            qrCard {
                Image("TonGlyph", bundle: .module)
                    .resizable()
                    .scaledToFit()
                    .frame(width: 26, height: 26)
                    .foregroundStyle(.white)
                    .frame(width: 52, height: 52)
                    .background(Color.tonBrandBlue, in: Circle())
                    .padding(4)
                    .background(.white, in: RoundedRectangle(cornerRadius: 16))
            }
        }
        .padding(.vertical, 16)
    }

    private func qrScreen(_ wallet: WalletsListEntry) -> some View {
        VStack(spacing: 20) {
            qrCaption("Scan the QR code below with your phone’s or \(wallet.displayName)’s camera")
            qrCard {
                walletIcon(wallet, size: 52)
                    .padding(4)
                    .background(.white, in: RoundedRectangle(cornerRadius: 16))
            }
        }
        .padding(.vertical, 16)
    }

    private func qrCaption(_ text: String) -> some View {
        Text(text)
            .font(.subheadline)
            .foregroundStyle(.secondary)
            .multilineTextAlignment(.center)
            .padding(.horizontal, 32)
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
        .frame(maxWidth: .infinity)
        .aspectRatio(1, contentMode: .fit)
        .padding(20)
        .background(.white, in: RoundedRectangle(cornerRadius: 24))
        .padding(.horizontal, 24)
    }

    // MARK: - footer: branding strip; on the wallet/QR screen — the wallet row with GET

    @ViewBuilder
    private var footer: some View {
        VStack(spacing: 0) {
            Divider()
            switch screen {
            case .wallet(let wallet, _), .qr(let wallet, _):
                walletFooter(wallet)
            default:
                brandFooter
            }
        }
        .padding(.bottom, 16)
        .background(footerBackground)
    }
    
    private var footerBackground: Color {
        #if canImport(UIKit)
        Color(uiColor: .systemGray5)
        #else
        Color(nsColor: .windowBackgroundColor)
        #endif
    }

    private var brandFooter: some View {
        HStack(spacing: 8) {
            Image("TonGlyph", bundle: .module)
                .resizable()
                .scaledToFit()
                .frame(width: 14, height: 14)
                .foregroundStyle(.white)
                .frame(width: 28, height: 28)
                .background(Color.tonBrandBlue, in: Circle())
            Text("TON ").font(.callout.weight(.heavy)) + Text("Connect").font(.callout)
            Spacer()
            headerIconButton("questionmark") { show(.help) }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
    }

    private func walletFooter(_ wallet: WalletsListEntry) -> some View {
        HStack(spacing: 12) {
            walletIcon(wallet, size: 36)
            Text(wallet.displayName).font(.body.weight(.semibold))
            Spacer()
            if let about = wallet.aboutURL {
                Link("GET", destination: about)
                    .font(.callout.weight(.bold))
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
    }
}

private extension Color {
    /// TON brand blue (#0098EA) — FIXED, not the system .blue: the badges sit on
    /// the always-white QR card and the footer backdrop, while systemBlue is an
    /// adaptive chameleon (#007AFF light / #0A84FF dark) that drifts toward cyan
    /// on a white background in dark mode.
    static let tonBrandBlue = Color(red: 0.0, green: 0.596, blue: 0.918)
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
