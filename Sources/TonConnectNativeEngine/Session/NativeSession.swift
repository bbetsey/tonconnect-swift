import Foundation

/// The native engine's own Codable schema for the persistent session (not the
/// @tonconnect/sdk storage schema). The nextRpcRequestId/lastWalletEventId
/// counters are persisted so id monotonicity survives a cold start.
struct NativeSession: Codable, Equatable {
    /// Record format version; future schema migrations read this field.
    var schemaVersion: Int = 1
    /// The session keypair from SessionCrypto.stringifyKeypair(), both halves hex.
    let publicKeyHex: String
    let secretKeyHex: String
    /// hex(publicKey): the app's client_id for GET /events.
    let sessionId: String
    /// The wallet's client_id ("to" in POST /message); appears after connect.
    var walletPublicKeyHex: String?
    /// The session's bridge (for connectUniversal, the bridge that answered first).
    var bridgeUrl: String?
    /// The last SSE frame's id — goes into last_event_id on reconnect.
    var lastEventId: String?
    /// The NEXT outgoing AppRequest id, strictly increasing (spec/rpc.md).
    var nextRpcRequestId: Int = 1
    /// The last seen incoming wallet-event id; ids ≤ this are rejected.
    var lastWalletEventId: Int?
    /// Raw JSON of the successful ConnectEvent, replayed as .connected on
    /// restore. A record without it cannot be restored: restore throws and the
    /// consumer connects again.
    var connectEventJSON: String? = nil
}
