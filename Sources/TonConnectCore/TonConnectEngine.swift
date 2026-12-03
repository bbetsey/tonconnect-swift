import Foundation

/// Engine abstraction — the swap boundary of this package. Every engine
/// (JSCoreEngine, NativeEngine) passes the same EngineConformanceSuite.
public protocol TonConnectEngine: Sendable {
    /// Sends a ConnectRequest to the wallet at `source` (universal link and
    /// bridge URL) and returns its ConnectEvent. The manifest URL is set when
    /// the engine is created.
    func connect(source: WalletConnectionSource, items: [ConnectItem]) async throws -> ConnectEvent
    /// "Second device" QR connect over the given bridges. The universal tc://
    /// link is published via `.connectLinkGenerated`; no wallet is opened on
    /// this device.
    func connectUniversal(bridgeURLs: [String], items: [ConnectItem]) async throws -> ConnectEvent
    /// Restores a persisted session without a wallet round trip.
    func restoreConnection() async throws
    /// Sends a `sendTransaction` request to the connected wallet.
    func sendTransaction(_ payload: SendTransactionPayload) async throws -> WalletResponse
    /// Sends a `signData` request to the connected wallet.
    func signData(_ payload: SignDataPayload) async throws -> WalletResponse
    /// Ends the session and notifies the wallet.
    func disconnect() async throws
    /// Events from the engine and the wallet (see ``TonConnectEvent``).
    var events: AsyncStream<TonConnectEvent> { get }
}

public extension TonConnectEngine {
    func connectUniversal(bridgeURLs: [String], items: [ConnectItem]) async throws -> ConnectEvent {
        throw TonConnectError.internalError(message: "connectUniversal is not supported by this engine")
    }
}
