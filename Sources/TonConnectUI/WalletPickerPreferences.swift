/// Options for the wallet picker's home screen (upstream @tonconnect/ui
/// `uiPreferences.isCompact`).
///
/// Pass them to ``WalletPickerSheet/init(tonConnect:preferences:)``, or to
/// ``TonConnectButton/init(_:pickerPreferences:)`` for the picker the button
/// opens. The defaults give the standard home screen.
public struct WalletPickerPreferences: Equatable, Sendable {
    /// Fold the wallets row away under the "Connect Telegram" button.
    ///
    /// An "Other wallets" button, showing the icons of the row's first wallets,
    /// unfolds the row in place of its heading. The row starts folded every
    /// time the picker appears. This only applies when the button is shown
    /// and the row has a wallet to show; otherwise the row is always shown.
    /// Off by default.
    public var isCompact: Bool

    /// Creates picker options; the defaults give the standard home screen.
    ///
    /// - Parameter isCompact: Fold the wallets row under the button above it;
    ///   see ``isCompact``.
    public init(isCompact: Bool = false) {
        self.isCompact = isCompact
    }
}
