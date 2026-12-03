import SwiftUI
import TonConnectCore

/// Opens a wallet link from the UI (the operation sheet's jumps, the QR
/// screens' "Open Link"). On iOS through `SystemWalletOpener`, direct-first
/// like the default engine (SwiftUI's `openURL` cannot request
/// `.universalLinksOnly`); elsewhere through `openURL`. A host's own
/// `WalletOpener` is not used here.
@MainActor
func openWalletLink(_ url: URL, fallback openURL: OpenURLAction) {
    #if canImport(UIKit)
    SystemWalletOpener().open(url)
    #else
    openURL(url)
    #endif
}
