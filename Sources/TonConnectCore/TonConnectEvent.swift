import Foundation

/// Events delivered on the engine's AsyncStream rather than as return values,
/// because they can arrive at any moment (e.g. a wallet-initiated disconnect).
public enum TonConnectEvent: Equatable, Sendable {
    case connected(ConnectEvent)
    case disconnected
    case transactionResponse(WalletResponse)
    case connectLinkGenerated(URL)
    /// An RPC request has been accepted by the bridge. The UI opens the wallet
    /// only after this (SDK parity: onRequestSent); a wallet opened earlier may
    /// not find the request.
    case requestSent
}
