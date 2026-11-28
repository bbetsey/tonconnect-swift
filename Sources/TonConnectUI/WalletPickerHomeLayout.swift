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

    /// - Parameters:
    ///   - wallets: The loaded wallets, rank ties already shuffled
    ///     (``WalletsListEntry/shufflingRankTies(_:)``).
    ///   - showsSecondaryButton: Promote Gram Wallet to its own button instead
    ///     of a tile in the row.
    init(wallets: [WalletsListEntry], showsSecondaryButton: Bool) {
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
    }

    /// Whether a promoted button sits above the row.
    var hasButtonAboveRow: Bool { primaryWallet != nil || secondaryWallet != nil }

    /// The label above the row (upstream en.json `walletModal.mobileUniversalModal.*`).
    var rowLabel: String { hasButtonAboveRow ? "Or choose another app:" : "Choose an app:" }

    /// The home screen's title (upstream en.json `walletModal.mobileUniversalModal.*`).
    var title: String { primaryWallet != nil ? "Use your Telegram wallet" : "Connect your TON wallet" }
}
