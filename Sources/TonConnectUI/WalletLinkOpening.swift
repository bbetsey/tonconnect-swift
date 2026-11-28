import SwiftUI
import TonConnectCore

/// Opens a wallet link from the UI — the operation sheet's jumps and the QR
/// screens' "Open Link".
///
/// On iOS this is `SystemWalletOpener`, the same direct-first sequence the
/// default engine uses on connect: SwiftUI's `openURL` cannot ask for
/// `.universalLinksOnly`, so it would always go the plain way, through Safari.
/// The facade does not expose the engine's opener, and the public
/// `WalletOpener` protocol must not grow a requirement, so a host's own opener
/// is not reachable here — these jumps never went through it before either.
/// Without UIKit nothing changes: the environment's `openURL`.
@MainActor
func openWalletLink(_ url: URL, fallback openURL: OpenURLAction) {
    #if canImport(UIKit)
    SystemWalletOpener().open(url)
    #else
    openURL(url)
    #endif
}
