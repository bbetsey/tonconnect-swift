import SwiftUI
import TonConnectCore
#if canImport(UIKit)
import UIKit
#elseif canImport(AppKit)
import AppKit
#endif

/// Wallet-picker bottom sheet, after @tonconnect/ui:
/// home → allWallets / wallet / qr, and home → homeQR. The screen is a single
/// enum; screens change by a crossfade. Selecting a wallet opens it through
/// connect(); the sheet itself opens only the QR screens' "Open Link" and the
/// wallet's "Get" page.
public struct WalletPickerSheet: View {

    /// Current sheet screen. `fromAll`: opened from All Wallets (where Back returns).
    private enum Screen: Equatable {
        case home
        case allWallets
        case wallet(WalletsListEntry, fromAll: Bool)
        case qr(WalletsListEntry, fromAll: Bool)
        case homeQR

        /// Tells one screen from another: a screen's view carries it as its
        /// identity, so a change of tag is what the crossfade runs on, and each
        /// screen reports its measured height under its own.
        var tag: String {
            switch self {
            case .home: return "home"
            case .allWallets: return "allWallets"
            case .wallet(let wallet, let fromAll): return "wallet:\(fromAll):\(wallet.id)"
            case .qr(let wallet, let fromAll): return "qr:\(fromAll):\(wallet.id)"
            case .homeQR: return "homeQR"
            }
        }
    }

    @ObservedObject var tonConnect: TonConnect
    @StateObject private var loader = WalletsListLoader()
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var colorScheme
    /// Liquid Glass or the classic look (`View.tonConnectLook(_:)`).
    @Environment(\.tcSurfaceLook) private var surfaceLook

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
    /// Height the wallet screen opened from home asks for, measured the same
    /// way. Zero until it is first laid out; the home height stands in.
    @State private var walletHeight: CGFloat = 0
    /// The height the sheet last left and the one it moved to, kept as detents:
    /// the sheet animates between detents only when both existed before the
    /// selection changed.
    @State private var compactHeights: Set<CGFloat> = []
    /// The bottom safe-area inset of the window the sheet is shown in. The
    /// system makes a sheet that much taller than the height its detent asks
    /// for, whether or not the sheet's content sees the inset (a sheet that
    /// floats clear of the screen's edge does not).
    @State private var windowBottomInset: CGFloat = 0
    /// The window's left and right safe-area insets: zero in portrait, the
    /// sensor housing's side and the other side in landscape. The sheet
    /// ignores the safe area, so its content keeps clear of them itself.
    @State private var windowSideInsets = WindowSideInsets()
    /// Compact in landscape on an iPhone, where the sheet takes the whole
    /// screen and its detents no longer apply.
    @Environment(\.verticalSizeClass) private var verticalSizeClass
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

    /// The home screen's options: the foldable row.
    private let preferences: WalletPickerPreferences

    /// Present this yourself only if you are not using ``TonConnectButton``,
    /// which opens the picker on its own. Shows the standard home screen.
    ///
    /// - Parameter tonConnect: The facade the picker connects through.
    public init(tonConnect: TonConnect) {
        self.init(tonConnect: tonConnect, preferences: WalletPickerPreferences())
    }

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
        ZStack(alignment: .topTrailing) {
            // The whole screen crossfades, its left button and title with it
            // (upstream `Crossfade`); only the close button stays put.
            screenLayout
                .id(screen.tag)
                .transition(PickerMotion.crossfade)
            if pinsHomeButton {
                headerIconButton(.qr, label: "Show QR Code") { startUniversalQR() }
                    .padding(.top, 16)
                    .padding(.leading, 16)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .transition(PickerMotion.crossfade)
            }
            headerIconButton(.close, label: "Close") { dismiss() }
                .padding(.top, 16)
                .padding(.trailing, 16)
        }
        // Clear of the sensor housing and the screen's corners in landscape.
        .padding(.leading, windowSideInsets.left)
        .padding(.trailing, windowSideInsets.right)
        // No ambient animation here: it would animate the content's size while
        // the system resizes the sheet. `minHeight: 0` keeps the frame at the
        // sheet's size so a taller screen hangs from its top.
        .frame(minHeight: 0, maxHeight: .infinity, alignment: .top)
        .background(GeometryReader { proxy in
            Color.clear.preference(key: SheetMetricsKey.self,
                                   value: SheetMetrics(width: proxy.size.width,
                                                       bottomSafeArea: proxy.safeAreaInsets.bottom))
        })
        .onPreferenceChange(SheetMetricsKey.self) { metrics in
            if metrics != sheetMetrics { sheetMetrics = metrics }
        }
        .onPreferenceChange(ContentHeightKey.self) { heights in
            // The screens that hug their content size the compact detent: home,
            // and the wallet and QR screens shown from it. The grid fills `.large`.
            // Only the screen on show counts: one fading out still reports.
            guard let height = heights[screen.tag], height > 0 else { return }
            if screen == .home {
                if height != homeHeight { homeHeight = height }
            } else if isCompactQRScreen {
                if height != qrHeight { qrHeight = height }
            } else if isCompactWalletScreen {
                if height != walletHeight { walletHeight = height }
            }
        }
        .presentationDetents(detents, selection: $detent)
        .presentationDragIndicator(.hidden)
        .tcSheetBackground()
        .onChange(of: detent) { newDetent in
            if newDetent != detentTarget { detent = detentTarget }
        }
        // a new height: make it a detent, then move the sheet to it
        .onChange(of: homeHeight) { _ in settle() }
        .onChange(of: qrHeight) { _ in settle() }
        .onChange(of: walletHeight) { _ in settle() }
        .onChange(of: windowBottomInset) { _ in settle() }
        .background(WindowInsetsReader { insets in
            if insets.bottom != windowBottomInset { windowBottomInset = insets.bottom }
            let sides = WindowSideInsets(left: insets.left, right: insets.right)
            if sides != windowSideInsets { windowSideInsets = sides }
        })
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
            if connected { dismiss() } // connected: close the sheet
        }
        .onDisappear { connectTask?.cancel() }
    }

    /// The compact detent: as tall as the screen on show needs, once measured —
    /// a QR screen its own height (the code, caption and buttons), the wallet
    /// screen its own (the status and the footer card), every other screen the
    /// home height.
    private var compactDetent: PresentationDetent {
        let height = compactDetentHeight
        return height > 0 ? .height(height) : .medium
    }

    private var compactDetentHeight: CGFloat {
        if isCompactQRScreen && qrDetentHeight > 0 { return qrDetentHeight }
        if isCompactWalletScreen && walletDetentHeight > 0 { return walletDetentHeight }
        return homeHeight
    }

    /// The detent height that makes the sheet exactly as tall as a QR screen:
    /// its measured height less what the system adds below the detent. The QR
    /// screens end with their buttons, so the sheet hugs them. (The home height
    /// is used as measured.)
    private var qrDetentHeight: CGFloat {
        qrHeight > 0 ? max(qrHeight - windowBottomInset, 1) : 0
    }

    /// The same for the wallet screen, which ends with its footer card 24pt
    /// above the sheet's bottom edge.
    private var walletDetentHeight: CGFloat {
        walletHeight > 0 ? max(walletHeight - windowBottomInset, 1) : 0
    }

    /// The sheet's detents: the home, wallet and QR heights, so each is there
    /// before a screen change selects it, the height the sheet last left, and
    /// `.large`.
    private var detents: Set<PresentationDetent> {
        let measured = [homeHeight, walletDetentHeight, qrDetentHeight].filter { $0 > 0 }
        let heights = compactHeights.union(measured)
        return Set(heights.map { PresentationDetent.height($0) }).union([compactDetent, .large])
    }

    /// Called an update after a height was measured, when it is already a
    /// detent: keeps the detent the sheet rests at next to it, and moves the
    /// sheet to where the screen on show belongs.
    private func settle() {
        let height = compactDetentHeight
        guard height > 0 else { return }
        compactHeights = compactHeights.filter { PresentationDetent.height($0) == detent }.union([height])
        detent = detentTarget
    }

    /// An iPhone in landscape: the sheet fills the short screen, which cannot
    /// hold every screen, so the screens scroll there.
    private var isLandscapeSheet: Bool { verticalSizeClass == .compact }

    /// The screen on show: its header (but for the close button), its content,
    /// and its footer at the bottom. The three measured heights add up to what
    /// the compact detent should be when the screen hugs its content.
    @ViewBuilder
    private var screenLayout: some View {
        let tag = screen.tag
        if !isLandscapeSheet || screen == .allWallets {
            // Portrait, and All Wallets, which scrolls its own grid under its
            // header.
            VStack(spacing: 0) {
                header
                    .measureHeight(of: tag)
                contentBand(tag)
                Spacer(minLength: 0)
                footerBand(tag)
            }
        } else if screen == .home {
            // Landscape home: the diamond and the title scroll with the
            // content; the QR button stays at its corner (`pinsHomeButton`),
            // as the close button does.
            ScrollView(.vertical, showsIndicators: false) {
                VStack(spacing: 0) {
                    header
                        .measureHeight(of: tag)
                    contentBand(tag)
                    footerBand(tag)
                }
            }
        } else {
            // Landscape, the other screens: the header stays, as on All
            // Wallets, and what is under it scrolls.
            VStack(spacing: 0) {
                header
                    .measureHeight(of: tag)
                ScrollView(.vertical, showsIndicators: false) {
                    VStack(spacing: 0) {
                        contentBand(tag)
                        footerBand(tag)
                    }
                }
            }
        }
    }

    /// The home screen's QR button pinned to the sheet's corner in landscape,
    /// where the home screen scrolls; the header keeps its place for it.
    private var pinsHomeButton: Bool { isLandscapeSheet && screen == .home }

    private func footerBand(_ tag: String) -> some View {
        footer
            .frame(maxWidth: SheetLayout.contentMaxWidth)
            .measureHeight(of: tag)
    }

    private func contentBand(_ tag: String) -> some View {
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
            // A column no wider than upstream's sheet, centred; the header's
            // corner buttons stay at the sheet's corners.
            .frame(maxWidth: SheetLayout.contentMaxWidth)
            .measureHeight(of: tag)
    }

    /// A QR screen: the universal one, or a wallet's, from wherever it was opened.
    private var isCompactQRScreen: Bool {
        switch screen {
        case .homeQR, .qr: return true
        default: return false
        }
    }

    /// The wallet screen, which hugs its content wherever it was opened from.
    private var isCompactWalletScreen: Bool {
        if case .wallet = screen { return true }
        return false
    }

    /// The detent the screen belongs at: All Wallets fills `.large`; every other
    /// screen, a wallet opened from All Wallets included, hugs its content
    /// (`fromAll` only decides where Back returns).
    private var detentTarget: PresentationDetent {
        switch screen {
        case .allWallets: return .large
        case .home, .wallet, .qr, .homeQR: return compactDetent
        }
    }

    private func reshuffleWallets() {
        shuffledFrom = loader.wallets
        shuffledWallets = WalletsListEntry.shufflingRankTies(loader.wallets)
    }

    private var layout: WalletPickerHomeLayout {
        WalletPickerHomeLayout(wallets: shuffledWallets, isCompact: preferences.isCompact)
    }

    private func show(_ newScreen: Screen) {
        screen = newScreen
        detent = detentTarget
        copiedResetTask?.cancel() // "Copied" belongs to the QR screen it was tapped on
        isLinkCopied = false
    }

    // MARK: - header (circle buttons; title and subtitle depend on the screen)

    /// Strings follow upstream's en.json (`walletModal.*`, `common.*`).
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
                        .padding(.horizontal, 52) // 8pt clear of the side circle buttons
                        .frame(minHeight: Self.headerButtonSize) // centred on the circle buttons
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
                        // Its place only, when it is pinned to the corner instead.
                        headerIconButton(.qr, label: "Show QR Code") { startUniversalQR() }
                            .hidden(pinsHomeButton)
                    } else {
                        headerIconButton(.back, label: "Back") { goBack() }
                    }
                    Spacer()
                }
            }
            // The pressed diamond swells over the title under it.
            .zIndex(1)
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

    /// The diamond shows on the home screen only when it leads with the
    /// Telegram button.
    private var showsDiamond: Bool {
        screen == .home && !loader.wallets.isEmpty && layout.primaryWallet != nil
    }

    /// The side of the header's circle buttons (upstream `sheetIconButton`).
    private static let headerButtonSize: CGFloat = 44

    /// Header circle button (upstream `IconButtonStyled`): a 22pt icon on a
    /// 44pt circle, in the text colour; Liquid Glass, or a chip in the classic look.
    /// `label` is its accessibility label.
    private func headerIconButton(_ glyph: TCGlyph, label: String,
                                  action: @escaping () -> Void) -> some View {
        Button(action: action) {
            glyph.view
                .frame(width: TCGlyph.sheetIconSide, height: TCGlyph.sheetIconSide)
                .foregroundStyle(.primary)
                .frame(width: Self.headerButtonSize, height: Self.headerButtonSize)
                .tcHeaderCircleBackground()
        }
        .tcPressScale(PressScale.headerButton)
        .accessibilityLabel(label)
    }

    /// Back: the wallet screen and the universal QR cancel the attempt and
    /// return to where they were opened from; a wallet's QR returns to its
    /// wallet screen; All Wallets returns home.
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

    // MARK: - home: CTA + "Or choose another app:" (or the compact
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
                    .foregroundStyle(.white)
                    .padding(.horizontal, 16)
                    .frame(maxWidth: .infinity, minHeight: Self.connectButtonMinHeight)
                    .tcTelegramButtonBackground()
                    .overlay { ShineOverlay(schedule: .connectButton).clipShape(Capsule()) }
                }
                .tcPressScale(PressScale.fullWidthButton)
            }
            if layout.isRowFoldable {
                otherWalletsToggle(layout.toggleWallets)
            }
            if layout.showsRowLabel {
                Text(layout.rowLabel)
                    .font(.subheadline)
                    .tcSecondaryText()
            }
            if !layout.isRowFoldable || isRowUnfolded {
                walletsRow(layout)
                    .transition(reduceMotion ? .identity : PickerMotion.foldingRow)
            }
        }
        .padding(.horizontal, 24)
        .padding(.top, 24)
        // Its ideal height whatever the sheet offers: measured in a sheet still
        // too short for an unfolding row, a squeezed layout would report less
        // than it needs and the sheet would reach its height in several steps.
        .fixedSize(horizontal: false, vertical: true)
    }

    /// "Connect Telegram"'s minimum height (upstream `ConnectButtonStyled`'s
    /// `min-height: 54px`). A minimum, so enlarged text can still grow it.
    private static let connectButtonMinHeight: CGFloat = 54

    /// Compact mode's "Other wallets" toggle (upstream `OtherWalletsToggleStyled`):
    /// folded, a stack of the row's first icons, the label and a chevron down;
    /// unfolded, the icons fold away and fade and the chevron turns over, all
    /// with the row coming in under it. The sheet's height follows the row
    /// through the measured home height. With Reduce Motion the row and the
    /// toggle change at once.
    private func otherWalletsToggle(_ thumbnails: [WalletsListEntry]) -> some View {
        Button { isRowUnfolded.toggle() } label: {
            HStack(spacing: 0) {
                if !thumbnails.isEmpty {
                    toggleThumbnailStack(thumbnails)
                        .padding(.trailing, 6)
                        // the fade is quicker than the folding
                        .opacity(isRowUnfolded ? 0 : 1)
                        .animation(reduceMotion ? nil : TimingCurve.standard.animation(
                            duration: PickerMotion.toggleIconsFadeDuration), value: isRowUnfolded)
                        .frame(width: isRowUnfolded ? 0 : Self.toggleStackWidth(thumbnails.count) + 6,
                               alignment: .leading)
                        .clipped()
                        .animation(reduceMotion ? nil : PickerMotion.resize, value: isRowUnfolded)
                }
                Text("Other wallets")
                    .font(.subheadline.weight(.medium))
                Image(systemName: "chevron.down")
                    .font(.caption2.weight(.semibold))
                    .rotationEffect(.degrees(isRowUnfolded ? 180 : 0))
                    .animation(reduceMotion ? nil : PickerMotion.resize, value: isRowUnfolded)
                    .padding(.leading, 6)
            }
            .foregroundStyle(.primary)
            .padding(.leading, 18)
            .padding(.trailing, 16)
            .frame(minHeight: 44)
            .tcSecondaryPillBackground()
        }
        .tcPressScale(PressScale.none)
        .accessibilityValue(isRowUnfolded ? "Expanded" : "Collapsed")
    }

    /// The width of the toggle's icon stack: the first icon with its ring, and
    /// each next one showing 10pt less than its own ringed width.
    private static func toggleStackWidth(_ count: Int) -> CGFloat {
        // Written as a loop to keep type-checking fast.
        var width: CGFloat = 0
        for index in 0..<count {
            let ringed = CGFloat(20 - 2 * index) + 4
            let overlap: CGFloat = index == 0 ? 0 : 10
            width += ringed - overlap
        }
        return width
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
                    .background(TCPalette.toggleIconRing(surfaceLook, colorScheme),
                                in: RoundedRectangle(cornerRadius: (size * 0.3).rounded() + 2))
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
                    walletCell(wallet, iconSize: 64, effects: layout.rowIconEffects(for: wallet))
                    Spacer(minLength: 8)
                }
                viewAllTile(layout.collageWallets)
            }
        } else {
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .top, spacing: 8) {
                    ForEach(layout.rowWallets) { wallet in
                        walletCell(wallet, iconSize: 64, effects: layout.rowIconEffects(for: wallet))
                            .frame(maxWidth: .infinity)
                    }
                }
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(alignment: .top, spacing: 16) {
                        ForEach(layout.rowWallets) { wallet in
                            walletCell(wallet, iconSize: 64, effects: layout.rowIconEffects(for: wallet))
                        }
                    }
                    // Room inside the scrolling area for the glow under Gram
                    // Wallet's icon, taken back out of the layout below.
                    .padding(Self.glowReach)
                }
                .padding(-Self.glowReach)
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
                .tcViewAllTileBackground()
                Text("View all\nwallets")
                    .font(.caption)
                    .multilineTextAlignment(.center)
                    .lineLimit(2)
            }
            .frame(minHeight: 44)
        }
        .tcPressScale(PressScale.walletTile)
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
                    walletCell(wallet, iconSize: 64, round: isTelegram(wallet),
                               effects: layout.gridIconEffects(for: wallet))
                }
            }
            .padding(16)
        }
    }

    // MARK: - shared wallet cell

    private func walletCell(_ wallet: WalletsListEntry, iconSize: CGFloat, round: Bool = false,
                            effects: WalletPickerHomeLayout.IconEffects = .init()) -> some View {
        Button { select(wallet) } label: {
            VStack(spacing: 4) {
                walletIcon(wallet, size: iconSize, round: round)
                    .overlay {
                        if effects.shines {
                            ShineOverlay(schedule: .walletIcon)
                                .clipShape(iconShape(size: iconSize, round: round))
                        }
                    }
                    .background {
                        if effects.glows { iconGlow(size: iconSize, round: round) }
                    }
                Text(wallet.displayName).font(.caption).lineLimit(1)
            }
            .frame(minHeight: 44)
        }
        .tcPressScale(PressScale.walletTile)
    }

    /// How far the glow reaches beyond the icon: its 2pt spread and 20pt blur.
    private static let glowReach: CGFloat = 22

    /// Glow under Gram Wallet's icon: `box-shadow: 0 0 20px 2px` of the connect
    /// blue, stronger in the dark theme. Behind the icon, so it adds nothing to
    /// the tile's size.
    private func iconGlow(size: CGFloat, round: Bool) -> some View {
        iconShape(size: size, round: round)
            .fill(Color.tcConnectBlue(colorScheme).opacity(colorScheme == .dark ? 0.45 : 0.35))
            .padding(-2)
            .blur(radius: 10)
            .allowsHitTesting(false)
    }

    private func iconShape(size: CGFloat, round: Bool) -> AnyShape {
        round ? AnyShape(Circle()) : AnyShape(RoundedRectangle(cornerRadius: (size * 0.24).rounded()))
    }

    /// A wallet's icon: a rounded square, or a circle where upstream draws it round.
    private func walletIcon(_ wallet: WalletsListEntry, size: CGFloat, round: Bool = false) -> some View {
        walletImage(wallet)
            .frame(width: size, height: size)
            .clipShape(iconShape(size: size, round: round))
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

    // MARK: - select

    private func select(_ wallet: WalletsListEntry) {
        guard let source = wallet.makeConnectionSource() else { return }
        if case .wallet = screen {} else {
            show(.wallet(wallet, fromAll: screen == .allWallets))
        }
        connectionFailed = false
        connectionDeclined = false
        connectTask?.cancel()
        connectTask = Task {
            do {
                try await tonConnect.connect(source: source,
                                              items: [.tonAddress(network: nil),
                                                      .tonProof(payload: "tcui-\(UUID().uuidString)")])
            } catch {
                // A cancelled attempt (Retry, Back, the sheet closing) shows nothing.
                guard !Task.isCancelled else { return }
                // Stay on the wallet screen: "declined" when the wallet refused,
                // "failed" otherwise.
                if case TonConnectError.walletDeclined = error { connectionDeclined = true }
                connectionFailed = true
            }
        }
    }

    // MARK: - wallet screen

    /// Wallet screen: at least 232pt tall with the status centred; icon 18pt
    /// over the text, text 20pt over the buttons, buttons 24pt over the footer.
    private func walletScreen(_ wallet: WalletsListEntry, fromAll: Bool) -> some View {
        VStack(spacing: 0) {
            // Upstream `WalletStatusIconStyled`: waiting, or error once the attempt failed.
            WalletStatusIcon(status: connectionFailed ? .error : .waiting, round: isTelegram(wallet)) {
                walletImage(wallet)
            }
            .padding(.bottom, 18)
            Text(connectionFailed
                 ? (connectionDeclined ? "Connection declined" : "Connection failed")
                 : "Continue in \(wallet.displayName)…")
                .font(.body)
                .foregroundStyle(connectionFailed ? AnyShapeStyle(.primary) : TCPalette.secondaryText(surfaceLook, colorScheme))
                .multilineTextAlignment(.center)
                .padding(.horizontal, 8) // 24pt from the sheet's sides, with the screen's 16
                .padding(.bottom, 20)
            HStack(spacing: 8) {
                // Retry is filled once the attempt failed.
                Button { select(wallet) } label: {
                    SmallPill(title: "Retry", glyph: .retry,
                              appearance: connectionFailed ? .filled : .primary)
                }
                .tcPressScale(PressScale.smallButton)
                if tonConnect.connectLink != nil {
                    Button { show(.qr(wallet, fromAll: fromAll)) } label: {
                        SmallPill(title: "Show QR Code", glyph: .qr, appearance: .primary)
                    }
                    .tcPressScale(PressScale.smallButton)
                }
            }
            .padding(.bottom, 24)
        }
        .frame(maxWidth: .infinity, minHeight: Self.walletBodyMinHeight)
        .padding(.top, 7)
        .padding(.horizontal, 16)
        // Its ideal height whatever the sheet offers, as home's.
        .fixedSize(horizontal: false, vertical: true)
    }

    /// Upstream `BodyStyled`'s `min-height: 232px`.
    private static let walletBodyMinHeight: CGFloat = 232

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
    /// device; uses every SSE bridge in the list.
    private func startUniversalQR() {
        let wallets = loader.wallets
        guard !WalletsListEntry.sseBridgeURLs(of: wallets).isEmpty else { return }
        show(.homeQR)
        connectTask?.cancel()
        connectTask = Task {
            try? await tonConnect.connectWithQR(wallets: wallets,
                                                items: [.tonAddress(network: nil),
                                                        .tonProof(payload: "tcui-\(UUID().uuidString)")])
        }
    }

    /// Both QR screens, top to bottom: the title (in the header), the code,
    /// what to do with it, then Open Link and Copy Link.
    private var universalQRScreen: some View {
        qrLayout(caption: "Scan with your mobile\u{00A0}wallet") {
            // Upstream `QrDiamond`: the diamond over the cleared middle of the
            // code, its 75pt box larger than the 60pt logo area. Small in
            // the code, it swells more than the large one while pressed.
            DiamondView(size: 75, pressScale: 2.75)
        }
    }

    private func qrScreen(_ wallet: WalletsListEntry) -> some View {
        qrLayout(caption: "Scan the\u{00A0}QR code with your phone’s\u{00A0}or\u{00A0}\(wallet.displayName)’s camera") {
            // Upstream `ImageStyled` in its `ImageBackground`: a 48pt picture
            // of radius 12 in the 60pt logo area cleared for it.
            walletImage(wallet)
                .frame(width: 48, height: 48)
                .clipShape(RoundedRectangle(cornerRadius: 12))
                .frame(width: 60, height: 60)
        }
    }

    /// Shared QR layout: card 25pt under the header buttons, caption 14pt under
    /// the card, buttons 32pt under the caption; every part has a definite
    /// height, so the measured height is what the screen needs.
    // The captions carry non-breaking spaces where upstream's en.json has them
    // ("phone’s or <wallet>’s" stays together).
    private func qrLayout(caption: String, @ViewBuilder logo: () -> some View) -> some View {
        VStack(spacing: 0) {
            qrCard(overlay: logo)
            Text(caption)
                .font(.subheadline)
                .tcSecondaryText()
                .multilineTextAlignment(.center)
                .padding(.horizontal, 32)
                .padding(.top, 14)
            qrLinkButtons
                .padding(.top, 32)
        }
        .padding(.top, 25)
        .fixedSize(horizontal: false, vertical: true)
    }

    /// The side of the QR card (upstream `qrSheetBoxSize`): 272pt, centred, or
    /// the sheet's width less 20pt margins where that is narrower.
    private var qrCardSide: CGFloat {
        min(272, max(sheetMetrics.width - 2 * 20, 0))
    }

    /// The white card of the code (upstream `QrCodeBackground`: 16pt of white
    /// around the code, corners of radius 28); the overlay is a logo centred
    /// over the blank the code leaves for its 60pt area (upstream
    /// `imgSizeDefault`), with no backdrop of its own.
    private func qrCard(@ViewBuilder overlay: () -> some View) -> some View {
        ZStack {
            if let link = tonConnect.connectLink {
                QRCodeView(url: link, logoSide: 60)
            } else {
                TCSpinner(size: 32)
            }
            overlay()
        }
        .padding(16)
        .frame(width: qrCardSide, height: qrCardSide)
        .background(.white, in: RoundedRectangle(cornerRadius: 28))
    }

    /// Open Link and Copy Link (upstream `ButtonsWrapper`), both on the link the
    /// QR encodes; disabled until the connect attempt has published it.
    private var qrLinkButtons: some View {
        let link = tonConnect.connectLink
        return HStack(spacing: 10) {
            Button { if let link { openConnectLink(link) } } label: {
                qrLinkLabel("Open Link")
            }
            .tcPressScale(PressScale.smallButton)
            Button { if let link { copyConnectLink(link) } } label: {
                qrLinkLabel(isLinkCopied ? "Copied" : "Copy Link")
            }
            .tcPressScale(PressScale.smallButton)
        }
        .disabled(link == nil)
        .padding(.horizontal, 20)
    }

    /// Upstream `ActionButton`: a secondary button, the half-white chip, at
    /// least 52pt tall and as wide as its half of the row.
    private func qrLinkLabel(_ title: String) -> some View {
        Text(title)
            .font(.callout.weight(.medium))
            .foregroundStyle(.primary)
            .lineLimit(1)
            .padding(.horizontal, 20)
            .frame(maxWidth: .infinity, minHeight: 52)
            .tcSecondaryPillBackground()
    }

    /// Opens the link the QR shows in this attempt, with the return strategy
    /// added the way the engines add it when connect() opens a wallet — the
    /// attempt keeps waiting, nothing is restarted.
    private func openConnectLink(_ link: URL) {
        openWalletLink(WalletLink.appendingReturnStrategy(tonConnect.returnStrategy.queryValue, to: link),
                       fallback: openURL)
    }

    /// Copies the link as the QR encodes it and reads "Copied" for 1.5s; a
    /// second tap starts the 1.5s over.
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

    // MARK: - footer: the wallet's banner with Get on the wallet screen, otherwise a bottom inset

    /// What the home indicator covers at the sheet's bottom: the larger of the
    /// window's bottom inset, where the sheet meets the screen's edge (before
    /// iOS 26, or in landscape), and the sheet's own bottom safe area. The
    /// system places the sheet by its version, whatever the look.
    private var homeIndicatorInset: CGFloat {
        let isEdgeAttached = !SurfaceLook.systemHasLiquidGlass || isLandscapeSheet
        let attachedInset = isEdgeAttached ? windowBottomInset : 0
        return max(attachedInset, sheetMetrics.bottomSafeArea)
    }

    @ViewBuilder
    private var footer: some View {
        switch screen {
        case .wallet(let wallet, _):
            // Footer chip: 16pt from the sides, 24pt above the bottom edge,
            // clear of the home indicator.
            walletFooter(wallet)
                .padding(.horizontal, 16)
                .padding(.bottom, homeIndicatorInset + 24)
        case .qr, .homeQR:
            // The QR screens end with their buttons, 24pt above the sheet's
            // bottom edge; the wallet's banner is on the wallet screen only.
            Color.clear
                .frame(height: homeIndicatorInset + 24)
        case .allWallets:
            // The grid scrolls to here: its last row stops clear of the home
            // indicator where the sheet meets the screen's edge.
            Color.clear
                .frame(height: homeIndicatorInset + 16)
        default:
            // The sheet ignores the safe area, so a screen with no footer keeps
            // its content clear of the bottom edge and the home indicator here.
            Color.clear
                .frame(height: sheetMetrics.bottomSafeArea + 16)
        }
    }

    private func walletFooter(_ wallet: WalletsListEntry) -> some View {
        HStack(spacing: 12) {
            walletImage(wallet)
                .frame(width: 40, height: 40)
                .clipShape(RoundedRectangle(cornerRadius: 11))
            Text(wallet.displayName).font(.body.weight(.semibold))
            Spacer(minLength: 0)
            if let about = wallet.aboutURL {
                Button { openURL(about) } label: {
                    SmallPill(title: "Get", appearance: .plain)
                }
                .tcPressScale(PressScale.smallButton)
            }
        }
        .padding(EdgeInsets(top: 12, leading: 14, bottom: 12, trailing: 12))
        .tcChipBackground(in: RoundedRectangle(cornerRadius: 20))
    }
}

/// The sheet's width and how much of its bottom the safe area covers (the home
/// indicator; zero where there is none).
private struct SheetMetrics: Equatable {
    var width: CGFloat = 0
    var bottomSafeArea: CGFloat = 0
}

/// Subtrees that report nothing pass the zero default, possibly after the real
/// value; with a single reporter the largest value is the real one.
private struct SheetMetricsKey: PreferenceKey {
    static let defaultValue = SheetMetrics()
    static func reduce(value: inout SheetMetrics, nextValue: () -> SheetMetrics) {
        let next = nextValue()
        value = SheetMetrics(width: max(value.width, next.width),
                             bottomSafeArea: max(value.bottomSafeArea, next.bottomSafeArea))
    }
}

/// For each screen, by its tag, the sum of the measured heights of its three
/// bands (header, content, footer) — what the compact detent should be when
/// that screen hugs its content. Keyed by screen because two are laid out
/// while one fades into the other, and a plain sum would add them together.
/// Subtrees that report nothing contribute an empty dictionary, which changes
/// no sum.
private struct ContentHeightKey: PreferenceKey {
    static let defaultValue: [String: CGFloat] = [:]
    static func reduce(value: inout [String: CGFloat], nextValue: () -> [String: CGFloat]) {
        value.merge(nextValue(), uniquingKeysWith: +)
    }
}

private extension View {
    func measureHeight(of screenTag: String) -> some View {
        background(GeometryReader { proxy in
            Color.clear.preference(key: ContentHeightKey.self, value: [screenTag: proxy.size.height])
        })
    }
}

/// The window's safe-area insets the sheet needs (its top is the sheet's own).
private struct WindowInsets: Equatable {
    var bottom: CGFloat = 0
    var left: CGFloat = 0
    var right: CGFloat = 0
}

/// The left and right ones, kept apart from the bottom so the detent maths
/// only re-runs when the bottom changes.
private struct WindowSideInsets: Equatable {
    var left: CGFloat = 0
    var right: CGFloat = 0
}

#if canImport(UIKit)
/// Reports the safe-area insets of the window the view is in, again whenever
/// they change (on rotation).
private struct WindowInsetsReader: UIViewRepresentable {
    var onChange: (WindowInsets) -> Void

    func makeUIView(context: Context) -> Probe {
        let probe = Probe()
        probe.isUserInteractionEnabled = false
        probe.onChange = onChange
        return probe
    }

    func updateUIView(_ probe: Probe, context: Context) {
        probe.onChange = onChange
    }

    final class Probe: UIView {
        var onChange: ((WindowInsets) -> Void)?
        private var reported: WindowInsets?

        override func didMoveToWindow() {
            super.didMoveToWindow()
            report()
        }

        override func layoutSubviews() {
            super.layoutSubviews()
            report()
        }

        override func safeAreaInsetsDidChange() {
            super.safeAreaInsetsDidChange()
            report()
        }

        private func report() {
            guard let window else { return }
            let insets = WindowInsets(bottom: window.safeAreaInsets.bottom,
                                      left: window.safeAreaInsets.left,
                                      right: window.safeAreaInsets.right)
            guard insets != reported else { return }
            reported = insets
            // Reported after the current layout pass.
            DispatchQueue.main.async { [weak self] in self?.onChange?(insets) }
        }
    }
}
#else
/// Without UIKit there are no such insets to report.
private struct WindowInsetsReader: View {
    var onChange: (WindowInsets) -> Void
    var body: some View { Color.clear }
}
#endif

private extension View {
    /// Keeps the view's place but neither draws it nor lets it be tapped.
    @ViewBuilder
    func hidden(_ isHidden: Bool) -> some View {
        if isHidden { hidden() } else { self }
    }
}
