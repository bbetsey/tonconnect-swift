/// Options for the wallet picker's home screen (upstream @tonconnect/ui
/// `uiPreferences.withSecondaryButton` and `uiPreferences.isCompact`).
///
/// Pass them to ``WalletPickerSheet/init(tonConnect:preferences:)``, or to
/// ``TonConnectButton/init(_:pickerPreferences:)`` for the picker the button
/// opens. The defaults give the standard home screen.
public struct WalletPickerPreferences: Equatable, Sendable {
    /// Fold the wallets row away under the "Connect Telegram" button (and the
    /// Gram Wallet button with ``withSecondaryButton``).
    ///
    /// An "Other wallets" button, showing the icons of the row's first wallets,
    /// unfolds the row in place of its heading. The row starts folded every
    /// time the picker appears. This only applies when one of those buttons is
    /// shown and the row has a wallet to show; otherwise the row is always
    /// shown. Off by default.
    public var isCompact: Bool

    /// Show Gram Wallet as its own button under "Connect Telegram".
    ///
    /// When `false`, Gram Wallet is listed in the wallets row like any other
    /// wallet. Off by default.
    public var withSecondaryButton: Bool

    /// Creates picker options; the defaults give the standard home screen.
    ///
    /// - Parameters:
    ///   - isCompact: Fold the wallets row under the buttons above it; see ``isCompact``.
    ///   - withSecondaryButton: Give Gram Wallet its own button; see ``withSecondaryButton``.
    public init(isCompact: Bool = false, withSecondaryButton: Bool = false) {
        self.isCompact = isCompact
        self.withSecondaryButton = withSecondaryButton
    }
}
