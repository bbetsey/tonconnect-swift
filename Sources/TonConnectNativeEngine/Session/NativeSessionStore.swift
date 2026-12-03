import Foundation
import TonConnectCore

/// A thin typed wrapper over TonConnectStorage: the session is stored as ONE JSON
/// blob under its own versioned key. In production storage = Keychain;
/// secretKeyHex is never logged.
struct NativeSessionStore {
    private let storage: any TonConnectStorage
    private let sessionId: String

    init(storage: any TonConnectStorage, sessionId: String = SessionKey.defaultSessionId) {
        self.storage = storage
        self.sessionId = sessionId
    }

    /// The engine's own key, with the schema version in the field name (not the @tonconnect/sdk keys).
    private var key: String { SessionKey.make(sessionId: sessionId, field: "native.v1") }

    /// nil = no session (not an error); corrupt JSON = decodeFailure (not a silent nil).
    ///
    /// A record that parses is still checked, since the storage may be shared or
    /// supplied by the consumer: an unknown schema version or a counter out of
    /// range (nextRpcRequestId must be in 1..<Int.max so it can be incremented;
    /// lastWalletEventId must not be negative) throws `decodeFailure`.
    func load() async throws -> NativeSession? {
        guard let json = try await storage.get(key) else { return nil }
        let session: NativeSession
        do {
            session = try JSONDecoder().decode(NativeSession.self, from: Data(json.utf8))
        } catch {
            throw TonConnectError.decodeFailure("corrupt native session")
        }
        guard session.schemaVersion == 1 else {
            throw TonConnectError.decodeFailure("native session schema \(session.schemaVersion) is not supported")
        }
        guard (1..<Int.max).contains(session.nextRpcRequestId),
              (session.lastWalletEventId ?? 0) >= 0 else {
            throw TonConnectError.decodeFailure("native session counters out of range")
        }
        return session
    }

    func save(_ session: NativeSession) async throws {
        let data = try JSONEncoder().encode(session)
        try await storage.set(String(decoding: data, as: UTF8.self), forKey: key)
    }

    /// Removes only the native engine's key; other records (e.g. the JS SDK's) are left alone.
    func clear() async throws {
        try await storage.remove(key)
    }

    /// Returns the id for an outgoing AppRequest and persists the increment BEFORE
    /// returning: if the app dies right after a send, the next launch continues
    /// the sequence.
    func incrementNextRpcRequestId() async throws -> Int {
        guard var session = try await load() else {
            throw TonConnectError.internalError(message: "no native session for rpc id")
        }
        let current = session.nextRpcRequestId
        let (next, overflow) = current.addingReportingOverflow(1)
        guard !overflow else { // load() already refuses Int.max
            throw TonConnectError.internalError(message: "rpc request id counter exhausted")
        }
        session.nextRpcRequestId = next
        try await save(session)
        return current
    }

    /// Persists the id of an incoming SSE frame, so a reconnect after a cold
    /// start resumes from it. No session → no-op.
    func updateLastEventId(_ id: String) async throws {
        guard var session = try await load() else { return }
        session.lastEventId = id
        try await save(session)
    }

    /// Persists the id of a wallet event that passed the monotonicity check. No session → no-op.
    func updateLastWalletEventId(_ id: Int) async throws {
        guard var session = try await load() else { return }
        session.lastWalletEventId = id
        try await save(session)
    }
}
