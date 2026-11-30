import Foundation

/// Which wallets the picker's home screen and its All Wallets grid show, and
/// where (SDK parity: `mobile-universal-modal/index.tsx` and
/// `all-wallets-list-modal/index.tsx` of @tonconnect/ui 6.0.0). Pure: the sheet
/// hands it the loaded list with rank ties already shuffled, so the same input
/// always lays out the same way and tiles do not jump on re-render.
struct WalletPickerHomeLayout: Equatable {
    /// The built-in Telegram wallet, promoted to the primary button
    /// (upstream `TELEGRAM_WALLET_APP_NAME`). Not "telegram-wallet": that is
    /// Walt, an ordinary wallet that belongs in the row.
    static let telegramAppName = "telegram"
    /// Gram Wallet, promoted to its own full-width button only when the sheet
    /// asks for it (upstream `GRAM_WALLET_APP_NAME` with `withSecondaryButton`).
    static let gramWalletAppName = "gramwallet"
    /// More row candidates than this put the "View all wallets" tile in the row.
    static let maxWalletsWithoutViewAll = 7
    /// Tiles the row keeps in front of the "View all wallets" tile.
    static let walletsBeforeViewAll = 3
    /// Thumbnails in the "View all wallets" collage.
    static let collageSize = 4
    /// Icons on the "Other wallets" toggle of a foldable row.
    static let toggleThumbnailCount = 3

    /// The wallet behind the "Connect Telegram" button, if the list has one.
    let primaryWallet: WalletsListEntry?
    /// The wallet behind the full-width button under it, if that button is on.
    let secondaryWallet: WalletsListEntry?
    /// The tiles of the row, in order.
    let rowWallets: [WalletsListEntry]
    /// Whether the row ends with the "View all wallets" tile.
    let showsViewAllTile: Bool
    /// The thumbnails of that tile: the candidates right after ``rowWallets``.
    /// Empty when the tile is not shown.
    let collageWallets: [WalletsListEntry]
    /// The All Wallets grid: every loaded wallet, promoted ones included.
    let gridWallets: [WalletsListEntry]
    /// Whether the row folds away under an "Other wallets" toggle (upstream
    /// `isRowFoldable`): compact mode is on, a button sits above the row, and
    /// the row has a tile to unfold.
    let isRowFoldable: Bool

    /// - Parameters:
    ///   - wallets: The loaded wallets, rank ties already shuffled
    ///     (``WalletsListEntry/shufflingRankTies(_:)``).
    ///   - showsSecondaryButton: Promote Gram Wallet to its own button instead
    ///     of a tile in the row.
    ///   - isCompact: Fold the row under the buttons above it, when it can be.
    init(wallets: [WalletsListEntry], showsSecondaryButton: Bool, isCompact: Bool = false) {
        let promotedAppNames = showsSecondaryButton
            ? [Self.telegramAppName, Self.gramWalletAppName]
            : [Self.telegramAppName]
        primaryWallet = wallets.first { $0.appName == Self.telegramAppName }
        secondaryWallet = showsSecondaryButton ? wallets.first { $0.appName == Self.gramWalletAppName } : nil

        let candidates = WalletsListEntry.orderedByRank(
            wallets.filter { !promotedAppNames.contains($0.appName) }
        )
        showsViewAllTile = candidates.count > Self.maxWalletsWithoutViewAll
        if showsViewAllTile {
            rowWallets = Array(candidates.prefix(Self.walletsBeforeViewAll))
            collageWallets = Array(candidates.dropFirst(Self.walletsBeforeViewAll).prefix(Self.collageSize))
        } else {
            rowWallets = candidates
            collageWallets = []
        }
        gridWallets = WalletsListEntry.orderedByRank(wallets)
        isRowFoldable = isCompact
            && (primaryWallet != nil || secondaryWallet != nil)
            && !rowWallets.isEmpty
    }

    /// What draws the eye to a wallet's icon in a list (upstream `WalletItem`'s
    /// `glow` and `shine`).
    struct IconEffects: Equatable {
        /// A constant halo of the connect blue under the icon.
        var glows = false
        /// A light band crossing the icon twice, then stopping.
        var shines = false
    }

    /// The effects of a tile in the home row: Gram Wallet glows and shines
    /// (upstream `mobile-universal-modal`).
    func rowIconEffects(for wallet: WalletsListEntry) -> IconEffects {
        let isGram = wallet.appName == Self.gramWalletAppName
        return IconEffects(glows: isGram, shines: isGram)
    }

    /// The effects of a tile in the All Wallets grid (upstream
    /// `WalletLabeledItem`): Gram Wallet and Telegram shine; Gram Wallet also
    /// glows, unless Telegram stands in the same grid.
    func gridIconEffects(for wallet: WalletsListEntry) -> IconEffects {
        let isGram = wallet.appName == Self.gramWalletAppName
        let isTelegram = wallet.appName == Self.telegramAppName
        let besideTelegram = gridWallets.contains { $0.appName == Self.telegramAppName }
        return IconEffects(glows: isGram && !besideTelegram, shines: isGram || isTelegram)
    }

    /// Whether Gram Wallet's own button shines, fainter than Telegram's
    /// (upstream `GRAM_WALLET_SHINE_OPACITY`): not when the registry asks for a
    /// button with no fill.
    static func secondaryButtonShines(_ wallet: WalletsListEntry) -> Bool {
        wallet.ui?.isButtonTransparent != true
    }

    /// How much dimmer Gram Wallet's button shine is than Telegram's.
    static let secondaryButtonShineOpacity = 0.085

    /// Whether a promoted button sits above the row.
    var hasButtonAboveRow: Bool { primaryWallet != nil || secondaryWallet != nil }

    /// The icons on the "Other wallets" toggle: the row's first wallets
    /// (upstream `visibleWallets`). Empty when the row is not foldable.
    var toggleWallets: [WalletsListEntry] {
        isRowFoldable ? Array(rowWallets.prefix(Self.toggleThumbnailCount)) : []
    }

    /// Whether ``rowLabel`` is shown above the row: a foldable row has the
    /// "Other wallets" toggle in its place.
    var showsRowLabel: Bool { !isRowFoldable }

    /// The label above the row (upstream en.json `walletModal.mobileUniversalModal.*`).
    var rowLabel: String { hasButtonAboveRow ? "Or choose another app:" : "Choose an app:" }

    /// The home screen's title (upstream en.json `walletModal.mobileUniversalModal.*`).
    var title: String { primaryWallet != nil ? "Use your Telegram wallet" : "Connect your TON wallet" }
}
