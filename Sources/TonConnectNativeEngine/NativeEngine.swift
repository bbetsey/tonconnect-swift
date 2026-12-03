import Foundation
import os
import TonConnectCore
import TonConnectTransport
#if canImport(UIKit)
import UIKit
#endif

/// Native TonConnectEngine: SSE bridge with reconnect (ReconnectGateway),
/// RPC envelope codec (RPCEnvelope), NaCl box (SessionCrypto), persistence
/// (NativeSessionStore), error mapping (NativeErrorMapper). Emits all events
/// on a single stream.
public final class NativeEngine: TonConnectEngine, @unchecked Sendable {

    public let events: AsyncStream<TonConnectEvent>
    private let eventContinuation: AsyncStream<TonConnectEvent>.Continuation

    private let manifestUrl: String
    private let store: NativeSessionStore
    /// One subsystem for everything this package logs, so a consumer can filter
    /// it with one predicate.
    private static let log = Logger(subsystem: "tonconnect-swift", category: "Session")
    private let opener: any WalletOpener
    private let returnStrategy: ReturnStrategy
    private let sessionConfiguration: URLSessionConfiguration
    private let clock: any ReconnectClock
    /// One session for every bridge POST: a fresh URLSession per request forces a
    /// new DNS+TLS handshake each time, which costs seconds on mobile links.
    private let fetch: NativeFetch

    private let lock = NSLock()
    /// The connect attempt waiting for the wallet: its ticket and the attempt's
    /// sessionId. A cancel or a failure tears down only its own attempt, so
    /// connect A → cancel A → connect B leaves B intact.
    private struct PendingConnect {
        let attempt: String
        let continuation: CheckedContinuation<ConnectEvent, Error>
    }
    private var pendingConnect: PendingConnect?
    private var sessionCrypto: SessionCrypto?
    private var gateway: ReconnectGateway?
    /// The wallet's session client_id (the envelope's `from`), not the account key.
    private var walletPublicKey: [UInt8]?
    /// Account address (ton_addr reply) of the active session; fills `from` in
    /// sendTransaction when the caller leaves it nil.
    private var accountAddress: String?
    private var currentBridgeUrl: String?
    private var lastWalletEventId: Int?
    private var lifecycleObservers: [NSObjectProtocol] = []

    /// FIFO persistence chain: store writes run strictly in enqueue order, so a
    /// clear() cannot land between another write's load and save.
    private var persistChain: Task<Void, Never> = Task {}

    private func enqueuePersist(_ operation: @escaping @Sendable () async -> Void) {
        lock.lock()
        let previous = persistChain
        persistChain = Task {
            await previous.value
            await operation()
        }
        lock.unlock()
    }

    /// Enqueues a store write on the FIFO chain and logs a failure (subsystem
    /// `tonconnect-swift`) instead of swallowing it. A failed write is not fatal:
    /// the session stays in memory.
    private func persist(_ what: String,
                         _ write: @escaping @Sendable (NativeSessionStore) async throws -> Void) {
        let store = store
        enqueuePersist {
            do {
                try await write(store)
            } catch {
                Self.log.error("""
                    session store failed (\(what, privacy: .public)): \
                    \(String(describing: error), privacy: .public)
                    """)
            }
        }
    }

    /// Enqueues a result-returning operation on the FIFO chain. Used for the
    /// RPC-id increment (load-modify-save) so that parallel requests never get
    /// the same id.
    private func enqueuePersistReturning<T: Sendable>(
        _ operation: @escaping @Sendable () async -> T
    ) async -> T {
        let task: Task<T, Never> = lock.withLock {
            let previous = persistChain
            let task = Task<T, Never> {
                await previous.value
                return await operation()
            }
            persistChain = Task { _ = await task.value }
            return task
        }
        return await task.value
    }

    /// Tickets awaiting wallet RPC responses, keyed by AppRequest.id.
    private var pendingRPC: [String: CheckedContinuation<WalletResponse, Error>] = [:]
    private var pendingRPCTasks: [String: NativeFetchTask] = [:]
    /// Ids of requests that ended locally (cancelled, or POST failed or refused)
    /// while the wallet may still answer them. While any exist, id-less replies
    /// are not adopted. Cleared only by a wallet answer with that id
    /// (resolvePendingRPC) or a session boundary (failAllPendingRPC).
    private var retiredRPCIDs: Set<String> = []
    /// connectUniversal race: participants and the winner.
    private var universalGateways: [ReconnectGateway] = []
    private var universalWinner: ReconnectGateway?
    /// Bridges of the active universal race — unpause recreates the batch on
    /// wake while the race is still pending.
    private var universalBridgeURLs: [String] = []

    public convenience init(manifestUrl: String,
                            storage: any TonConnectStorage,
                            opener: any WalletOpener,
                            returnStrategy: ReturnStrategy = .back,
                            sessionConfiguration: URLSessionConfiguration = .ephemeral) {
        self.init(manifestUrl: manifestUrl, storage: storage, opener: opener,
                  returnStrategy: returnStrategy, sessionConfiguration: sessionConfiguration,
                  clock: SystemReconnectClock())
    }

    /// Designated init — internal: clock (an internal type) is a seam for deterministic tests.
    init(manifestUrl: String,
         storage: any TonConnectStorage,
         opener: any WalletOpener,
         returnStrategy: ReturnStrategy = .back,
         sessionConfiguration: URLSessionConfiguration = .ephemeral,
         clock: any ReconnectClock) {
        var continuation: AsyncStream<TonConnectEvent>.Continuation!
        self.events = AsyncStream { continuation = $0 }
        self.eventContinuation = continuation
        self.manifestUrl = manifestUrl
        self.store = NativeSessionStore(storage: storage)
        self.opener = opener
        self.returnStrategy = returnStrategy
        self.sessionConfiguration = sessionConfiguration
        self.fetch = NativeFetch(session: URLSession(configuration: sessionConfiguration))
        self.clock = clock
        subscribeToAppLifecycle()
    }

    deinit {
        eventContinuation.finish()
        for observer in lifecycleObservers { NotificationCenter.default.removeObserver(observer) }
        // A gateway outlives the engine unless closed: its watchdog Task holds
        // it through a 30s sleep, and after a pause it would re-subscribe to
        // the bridge.
        gateway?.close()
        for stale in universalGateways { stale.close() }
    }

    // MARK: - connect (synchronous prefix)

    public func connect(source: WalletConnectionSource, items: [ConnectItem]) async throws -> ConnectEvent {
        // Fresh session keypair; sessionId = hex(pk) = the app's client_id.
        let crypto = SessionCrypto()
        let link: URL
        do {
            link = try Self.buildConnectLink(universalLink: source.universalLink,
                                             manifestUrl: manifestUrl,
                                             sessionId: crypto.sessionId,
                                             items: items)
        } catch { throw NativeErrorMapper.map(error) }

        lock.withLock {
            sessionCrypto = crypto
            currentBridgeUrl = source.bridgeUrl
            lastWalletEventId = nil // new session — wallet-event count restarts (otherwise the replay guard would reject id=1)
            universalBridgeURLs = []
            universalWinner = nil
            // The previous wallet's identity ends here, so no request can be sent
            // to the new bridge encrypted for the old wallet.
            walletPublicKey = nil
            accountAddress = nil
        }
        // The previous session's tickets can never be answered, and its id counter
        // restarts here — leaving them would let a new request overwrite a live ticket.
        failAllPendingRPC(Self.sessionEndedError)

        // The pending session is persisted at connect (SDK parity), so a pause
        // while the wallet is open can resume the subscription; walletPublicKey
        // is filled in from the wallet's reply.
        let keypair = crypto.stringifyKeypair()
        let pendingSession = NativeSession(
            publicKeyHex: keypair.publicKey,
            secretKeyHex: keypair.secretKey,
            sessionId: crypto.sessionId,
            walletPublicKeyHex: nil,
            bridgeUrl: source.bridgeUrl,
            lastEventId: nil,
            nextRpcRequestId: 1,
            lastWalletEventId: nil
        )
        persist("save the pending session") { try await $0.save(pendingSession) }

        eventContinuation.yield(.connectLinkGenerated(link)) // clean, no ret (for QR/UI)
        // ret=back goes only into the opened link; NO await between the tap and open
        opener.open(appendingReturnStrategy(to: link))

        // The gateway opens inside awaitConnectEvent, after the ticket is
        // registered, so a frame delivered synchronously cannot arrive before
        // the ticket.
        return try await awaitConnectEvent(attempt: crypto.sessionId) { [self] in
            openGateway(bridgeUrl: source.bridgeUrl, clientId: crypto.sessionId, lastEventId: nil)
        }
    }

    /// Builds the connect link: the wallet's universal link plus v=2,
    /// id=<client_id>, r=<ConnectRequest JSON>; Telegram links carry them inside
    /// `startapp`.
    private static func buildConnectLink(universalLink: String, manifestUrl: String,
                                         sessionId: String, items: [ConnectItem]) throws -> URL {
        let request = ConnectRequest(manifestUrl: manifestUrl, items: items)
        
        let requestJSON = String(decoding: try JSONEncoder().encode(request), as: UTF8.self)
        // Telegram Mini App wallets (t.me / tg://) cannot receive arbitrary query
        // parameters — the connect payload must travel inside `startapp` with
        // Telegram's substitution encoding (SDK parity: generateTGUniversalLink).
        if WalletLink.isTelegram(universalLink) {
            return try buildTelegramConnectLink(universalLink: universalLink,
                                                sessionId: sessionId,
                                                requestJSON: requestJSON)
        }
        guard var components = URLComponents(string: universalLink) else {
            throw TonConnectError.internalError(message: "invalid wallet universal link")
        }
        components.queryItems = (components.queryItems ?? []) + [
            URLQueryItem(name: "v", value: "2"),
            URLQueryItem(name: "id", value: sessionId),
            URLQueryItem(name: "r", value: requestJSON),
        ]
        guard let url = components.url else {
            throw TonConnectError.internalError(message: "connect link generation failed")
        }
        return url
    }
    
    /// SDK parity (generateTGUniversalLink):
    /// `t.me/wallet?attach=wallet` → direct `t.me/wallet/start`, and the v/id/r
    /// params ride inside `startapp=tonconnect-<telegram-encoded>`.
    private static func buildTelegramConnectLink(universalLink: String,
                                                 sessionId: String,
                                                 requestJSON: String) throws -> URL {
        let params = "v=2&id=\(sessionId)&r=\(WalletLink.strictPercentEncode(requestJSON))"
        let payload = "tonconnect-" + WalletLink.encodeTelegramParameters(params)
        guard var components = URLComponents(string: universalLink) else {
            throw TonConnectError.internalError(message: "invalid wallet universal link")
        }
        WalletLink.convertToDirectLink(&components)
        components.queryItems = (components.queryItems ?? []) +
            [URLQueryItem(name: "startapp", value: payload)]
        guard let url = components.url else {
            throw TonConnectError.internalError(message: "connect link generation failed")
        }
        return url
    }

    /// Appends ret=<strategy> to the opened link (auto-return from the wallet);
    /// the Telegram special case lives in WalletLink.
    private func appendingReturnStrategy(to url: URL) -> URL {
        WalletLink.appendingReturnStrategy(returnStrategy.queryValue, to: url)
    }

    /// Recreates the SSE layer (connect/restore/wake): close the old gateway, open a new one.
    private func openGateway(bridgeUrl: String, clientId: String, lastEventId: String?) {
        lock.lock()
        let old = gateway
        let staleUniversal = universalGateways
        universalGateways = []
        let next = ReconnectGateway(bridgeUrl: bridgeUrl,
                                    clientId: clientId,
                                    initialLastEventId: lastEventId,
                                    sessionConfiguration: sessionConfiguration,
                                    clock: clock)
        gateway = next
        lock.unlock()
        old?.close()
        for stale in staleUniversal where stale !== old { stale.close() }
        next.onMessage = { [weak self] id, data in self?.handleIncoming(sseId: id, data: data) }
        next.start()
    }

    /// Waiting ticket under the lock: exactly one resume; cancel resolves with
    /// CancellationError; a repeated connect resolves the old ticket.
    /// afterRegistering is the subscription start point: it runs after the ticket
    /// is registered so a synchronously delivered frame cannot outrun the ticket.
    private func awaitConnectEvent(attempt: String,
                                   afterRegistering register: @escaping () -> Void = {}) async throws -> ConnectEvent {
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                lock.lock()
                let previous = pendingConnect
                pendingConnect = PendingConnect(attempt: attempt, continuation: continuation)
                lock.unlock()
                // The superseded attempt's state was already replaced by ours under
                // the lock in connect(); only its ticket is left to settle.
                previous?.continuation.resume(throwing: CancellationError())
                register()
                // Race: cancellation may arrive BEFORE the ticket is registered — re-check the flag.
                if Task.isCancelled {
                    resolvePendingConnect(.failure(CancellationError()), attempt: attempt)
                }
            }
        } onCancel: {
            resolvePendingConnect(.failure(CancellationError()), attempt: attempt)
        }
    }

    /// Exactly one resume: the pending ticket is taken under the lock and nilled
    /// before resolving. `attempt` restricts the resolution to one attempt's
    /// ticket (cancellation paths); nil resolves whichever attempt is current
    /// (a wallet frame — by construction it can only be for the current one).
    ///
    /// A failure is a session boundary for the attempt: whatever it set up —
    /// the SSE line, the keypair, the pending record in the store — is torn
    /// down, so a wallet that answers after a cancel, a timeout or a decline
    /// finds nothing to complete.
    private func resolvePendingConnect(_ result: Result<ConnectEvent, Error>, attempt: String? = nil) {
        let pending: PendingConnect? = lock.withLock {
            guard let current = pendingConnect else { return nil }
            if let attempt, current.attempt != attempt { return nil }
            pendingConnect = nil
            return current
        }
        guard let pending else { return }
        switch result {
        case .success(let event):
            pending.continuation.resume(returning: event)
        case .failure(let error):
            abandonAttempt(pending.attempt)
            pending.continuation.resume(throwing: error)
        }
    }

    /// Tears down one connect attempt, if it is still the current state: closes
    /// its gateways, forgets its keypair and bridge, and removes its pending
    /// record from the store — only that record (matched by sessionId and still
    /// unanswered), so a newer attempt's record is never touched. Runs on the
    /// FIFO chain like every store write.
    private func abandonAttempt(_ attempt: String) {
        let (g, universal): (ReconnectGateway?, [ReconnectGateway]) = lock.withLock {
            guard sessionCrypto?.sessionId == attempt else { return (nil, []) }
            let g = gateway
            gateway = nil
            let universal = universalGateways
            universalGateways = []
            universalBridgeURLs = []
            universalWinner = nil
            sessionCrypto = nil
            currentBridgeUrl = nil
            walletPublicKey = nil
            accountAddress = nil
            lastWalletEventId = nil
            return (g, universal)
        }
        g?.close()
        for stale in universal { stale.close() }
        persist("discard the abandoned pending session") { store in
            guard let record = try await store.load(),
                  record.sessionId == attempt, record.walletPublicKeyHex == nil else { return }
            try await store.clear()
        }
    }

    // MARK: - incoming frames (dispatch)

    private func handleIncoming(sseId: String?, data: String) {
        // Persist the id of every frame, so a reconnect after a cold start resumes
        // from the last frame.
        if let sseId, !sseId.isEmpty {
            persist("update last event id") { try await $0.updateLastEventId(sseId) }
        }
        // Bridge heartbeat frame (`data: heartbeat`), not an envelope; ignored
        // (JS SDK parity).
        if data == "heartbeat" { return }
        let (crypto, pinnedWallet) = lock.withLock { (sessionCrypto, walletPublicKey) }
        guard let crypto else { return }
        do {
            // Once a wallet is pinned, only its frames get past this line (see
            // RPCEnvelope.decodeIncoming) — a stranger who knows the public
            // client_id cannot answer the app's requests, re-pin the session or end it.
            let incoming = try RPCEnvelope.decodeIncoming(sseData: data, sessionCrypto: crypto,
                                                          expectedSender: pinnedWallet)
            dispatch(json: incoming.json, sseId: sseId, senderHex: incoming.senderPublicKeyHex,
                     walletPinned: pinnedWallet != nil)
        } catch {
            // An undecodable frame is ignored and listening continues; the
            // client_id is public, so anyone can post garbage to it.
            return
        }
    }

    /// First look at a decrypted frame: its event kind and event id. The id is
    /// read as a number or a numeric string, as ConnectEvent reads it.
    private struct IncomingProbe: Decodable {
        let event: String?
        let id: Int?

        private enum CodingKeys: String, CodingKey { case event, id }

        init(from decoder: Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            event = try container.decodeIfPresent(String.self, forKey: .event)
            if let number = try? container.decode(Int.self, forKey: .id) {
                id = number
            } else if let string = try? container.decode(String.self, forKey: .id) {
                id = Int(string)
            } else {
                id = nil
            }
        }
    }

    /// Before a wallet is pinned (a connect in flight) the only meaningful frame
    /// is the wallet's connect reply; a disconnect or an RPC reply from a key not
    /// accepted yet has nobody to speak for and is dropped.
    private func dispatch(json: String, sseId: String?, senderHex: String, walletPinned: Bool) {
        let probe = try? JSONDecoder().decode(IncomingProbe.self, from: Data(json.utf8))
        switch probe?.event {
        case "connect", "connect_error":
            handleConnectEvent(json: json, sseId: sseId, senderHex: senderHex)
        case "disconnect":
            // Wallet-initiated teardown; ConnectEvent does not decode this event,
            // so it needs its own branch.
            guard walletPinned else { return }
            handleWalletDisconnect(eventId: probe?.id)
        default:
            guard walletPinned else { return }
            handleWalletResponse(json: json) // "result"/"error" + "id" — a reply to an AppRequest
        }
    }

    /// Strict monotonicity of incoming wallet events:
    /// id ≤ already seen — a replay, rejected; a valid one is persisted.
    private func acceptWalletEventId(_ id: Int) -> Bool {
        lock.lock()
        if let seen = lastWalletEventId, id <= seen {
            lock.unlock()
            return false
        }
        lastWalletEventId = id
        lock.unlock()
        let store = store
        persist("update last wallet event id") { try await $0.updateLastWalletEventId(id) }
        return true
    }

    private func handleConnectEvent(json: String, sseId: String?, senderHex: String) {
        // A connect event with no connect in flight is ignored, so it cannot
        // re-pin the session or switch the account.
        guard lock.withLock({ pendingConnect != nil }) else { return }
        let connectEvent: ConnectEvent
        do { connectEvent = try JSONDecoder().decode(ConnectEvent.self, from: Data(json.utf8)) }
        catch {
            resolvePendingConnect(.failure(NativeErrorMapper.map(error)))
            return
        }
        let eventId: Int
        switch connectEvent {
        case .success(let id, _, _): eventId = id
        case .error(let id, _, _): eventId = id
        }
        guard acceptWalletEventId(eventId) else { return } // replay rejected

        switch connectEvent {
        case .success:
            completeConnect(connectEvent, json: json, sseId: sseId, senderHex: senderHex)
        case .error(_, let code, let message):
            // Typed rejection by code (300 = userDeclined) — no string sniffing.
            resolvePendingConnect(.failure(NativeErrorMapper.walletDeclined(code: code.rawValue,
                                                                            message: message)))
        }
    }

    private func completeConnect(
        _ connectEvent: ConnectEvent,
        json: String,
        sseId: String?,
        senderHex: String
    ) {
        // Pinning the wallet and taking the ticket happen under ONE lock: a cancel
        // racing this frame either finds the ticket gone (the frame won: the session
        // stands) or takes it first (the cancel won: sessionCrypto is nil by the
        // time it is read, and the frame is dropped). No state is ever half-pinned.
        let taken: (ticket: PendingConnect, crypto: SessionCrypto, bridgeUrl: String?, walletEventId: Int?)? =
            lock.withLock {
                guard let pending = pendingConnect, let crypto = sessionCrypto,
                      crypto.sessionId == pending.attempt else { return nil }
                pendingConnect = nil
                walletPublicKey = try? HexCoding.hexToByteArray(senderHex)
                accountAddress = Self.accountAddress(from: connectEvent)
                return (pending, crypto, currentBridgeUrl, lastWalletEventId)
            }
        guard let taken else { return }
        let keypair = taken.crypto.stringifyKeypair()
        let session = NativeSession(
            publicKeyHex: keypair.publicKey,
            secretKeyHex: keypair.secretKey,
            sessionId: taken.crypto.sessionId,
            walletPublicKeyHex: senderHex,
            bridgeUrl: taken.bridgeUrl,
            lastEventId: sseId,
            nextRpcRequestId: 1,
            lastWalletEventId: taken.walletEventId,
            connectEventJSON: json
        )
        persist("save the connected session") { try await $0.save(session) }
        eventContinuation.yield(.connected(connectEvent))
        taken.ticket.continuation.resume(returning: connectEvent)
    }

    /// Address from the ton_addr reply of a successful ConnectEvent (raw "wc:hex" form).
    private static func accountAddress(from event: ConnectEvent) -> String? {
        guard case .success(_, let payload, _) = event else { return nil }
        for item in payload.items {
            if case .tonAddress(let reply) = item { return reply.address }
        }
        return nil
    }

    /// Wallet-initiated end of session. Reaches here only from the
    /// pinned wallet's key (handleIncoming refuses every other sender before
    /// decrypting) and only past the monotonicity check — so neither a stranger
    /// who knows the client_id nor a replayed frame can tear the session down.
    /// Order: yield → clear → close (the event reaches observers before state teardown).
    private func handleWalletDisconnect(eventId: Int?) {
        guard let eventId, acceptWalletEventId(eventId) else { return }
        eventContinuation.yield(.disconnected)
        let store = store
        persist("clear the session") { try await $0.clear() } // only the native engine's key
        lock.lock()
        let g = gateway
        gateway = nil
        universalBridgeURLs = []
        sessionCrypto = nil
        walletPublicKey = nil
        accountAddress = nil
        lock.unlock()
        failAllPendingRPC(Self.sessionEndedError)
        g?.close()
    }

    // MARK: - restore

    public func restoreConnection() async throws {
        // Await the tail of the FIFO persistence chain: connect may have just
        // enqueued a save (a consumer may legitimately call restore right after connect).
        let chain = lock.withLock { persistChain }
        await chain.value

        let session: NativeSession?
        do { session = try await store.load() }
        catch { throw NativeErrorMapper.map(error) }
        guard let session, let bridgeUrl = session.bridgeUrl,
              session.walletPublicKeyHex != nil,
              let connectEventJSON = session.connectEventJSON else {
            // A pending session (no wallet reply) or a record without a saved
            // ConnectEvent cannot be restored: throw, so the facade goes to
            // .disconnected.
            throw TonConnectError.decodeFailure("no saved session to restore")
        }
        // The facade waits for .connected on the event stream; replay the saved
        // ConnectEvent. Decode before any side effects.
        let restoredEvent: ConnectEvent
        do { restoredEvent = try JSONDecoder().decode(ConnectEvent.self, from: Data(connectEventJSON.utf8)) }
        catch { throw NativeErrorMapper.map(error) }
        do {
            let crypto = try SessionCrypto(keyPair: (session.publicKeyHex, session.secretKeyHex))
            lock.withLock {
                sessionCrypto = crypto
                currentBridgeUrl = bridgeUrl
                lastWalletEventId = session.lastWalletEventId
                walletPublicKey = session.walletPublicKeyHex.flatMap { try? HexCoding.hexToByteArray($0) }
                accountAddress = Self.accountAddress(from: restoredEvent)
            }
            // Reopen SSE with the saved last_event_id — monotonicity continues.
            openGateway(bridgeUrl: bridgeUrl, clientId: session.sessionId,
                        lastEventId: session.lastEventId)
        } catch { throw NativeErrorMapper.map(error) }
        eventContinuation.yield(.connected(restoredEvent))
    }

    // MARK: - RPC (sendTransaction / signData / disconnect)

    public func sendTransaction(_ payload: SendTransactionPayload) async throws -> WalletResponse {
        // `from` defaults to the account address (JS SDK parity); Tonkeeper
        // drops a request without it.
        let account = lock.withLock { accountAddress }
        let filled: SendTransactionPayload
        if payload.from == nil, let account {
            filled = SendTransactionPayload(validUntil: payload.validUntil,
                                            network: payload.network,
                                            from: account,
                                            messages: payload.messages)
        } else {
            filled = payload
        }
        let json: String
        do { json = try Self.encodeJSON(filled) }
        catch { throw NativeErrorMapper.map(error) }
        return try await performRPC(method: "sendTransaction", paramsJSON: [json])
    }

    public func signData(_ payload: SignDataPayload) async throws -> WalletResponse {
        let json: String
        do { json = try Self.encodeJSON(payload) }
        catch { throw NativeErrorMapper.map(error) }
        return try await performRPC(method: "signData", paramsJSON: [json])
    }

    /// Sends a disconnect notice to the bridge (no wallet reply is awaited), then
    /// ends the session locally regardless of the result: clears the record,
    /// closes the line, emits `.disconnected`. A delivery error is thrown
    /// afterwards, so the caller knows the wallet may still consider itself
    /// connected.
    public func disconnect() async throws {
        let (crypto, walletKey, bridgeUrl) = lock.withLock {
            (sessionCrypto, walletPublicKey, currentBridgeUrl)
        }
        guard let crypto, let walletKey, let bridgeUrl else {
            throw TonConnectError.internalError(message: "no active session to disconnect")
        }
        var deliveryError: Error?
        do {
            // Serialized increment through the FIFO chain (see performRPC).
            let idResult: Result<Int, Error> = await enqueuePersistReturning { [store] in
                do { return .success(try await store.incrementNextRpcRequestId()) }
                catch { return .failure(error) }
            }
            let id = String(try idResult.get())
            let body = try RPCEnvelope.rpcBody(DisconnectRequest(id: id),
                                               sessionCrypto: crypto, walletPublicKey: walletKey)
            let url = RPCEnvelope.messageURL(bridgeUrl: bridgeUrl,
                                             myClientId: crypto.sessionId,
                                             to: HexCoding.toHexString(walletKey),
                                             ttl: 300, topic: "disconnect")
            try await postToBridge(url: url, body: body)
        } catch { deliveryError = NativeErrorMapper.map(error) }

        // Local teardown, unconditionally. The clear goes through the same FIFO
        // chain as every write, but its failure is thrown rather than logged, so
        // a kept secret is never reported as a successful disconnect.
        let clearResult: Result<Void, Error> = await enqueuePersistReturning { [store] in
            do { try await store.clear(); return .success(()) }
            catch { return .failure(error) }
        }
        let g: ReconnectGateway? = lock.withLock {
            let g = gateway
            gateway = nil
            sessionCrypto = nil
            currentBridgeUrl = nil
            walletPublicKey = nil
            accountAddress = nil
            lastWalletEventId = nil
            return g
        }
        failAllPendingRPC(Self.sessionEndedError)
        g?.close()
        eventContinuation.yield(.disconnected) // observers get `.disconnected` on the stream
        if case .failure(let error) = clearResult { throw NativeErrorMapper.map(error) }
        if let deliveryError { throw deliveryError }
    }

    /// Shared RPC path: a monotonic id from the store (persisted BEFORE sending —
    /// so a crash cannot reuse an id), encrypt→base64→POST; the wallet's reply arrives as an SSE
    /// frame → handleWalletResponse.
    private func performRPC(method: String, paramsJSON: [String]) async throws -> WalletResponse {
        let (crypto, walletKey, bridgeUrl) = lock.withLock {
            (sessionCrypto, walletPublicKey, currentBridgeUrl)
        }
        guard let crypto, let walletKey, let bridgeUrl else {
            throw TonConnectError.internalError(message: "no active session for RPC \(method)")
        }
        let id: String
        let body: Data
        do {
            // The increment goes THROUGH the chain — it cannot outrun the
            // session save and is serialized against parallel sends (no duplicate ids).
            let idResult: Result<Int, Error> = await enqueuePersistReturning { [store] in
                do { return .success(try await store.incrementNextRpcRequestId()) }
                catch { return .failure(error) }
            }
            id = String(try idResult.get())
            body = try RPCEnvelope.rpcBody(AppRequest(method: method, params: paramsJSON, id: id),
                                           sessionCrypto: crypto, walletPublicKey: walletKey)
        } catch { throw NativeErrorMapper.map(error) }
        let url = RPCEnvelope.messageURL(bridgeUrl: bridgeUrl,
                                         myClientId: crypto.sessionId,
                                         to: HexCoding.toHexString(walletKey),
                                         ttl: 300, topic: method)
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<WalletResponse, Error>) in
                lock.lock()
                pendingRPC[id] = continuation
                lock.unlock()
                let task = fetch.post(url: url, body: body) { [weak self] result in
                    switch result {
                    case .failure(let error):
                        self?.retirePendingRPC(id: id, NativeErrorMapper.map(error))
                    case .success(let response) where !response.ok:
                        self?.retirePendingRPC(id: id, TonConnectError.network(
                            message: "bridge POST /message failed: \(response.status)"))
                    case .success:
                        // Delivered to the bridge; the wallet's reply arrives as an
                        // SSE frame. This is the signal the UI waits for before
                        // waking the wallet (SDK parity: onRequestSent).
                        self?.eventContinuation.yield(.requestSent)
                    }
                }
                lock.lock()
                pendingRPCTasks[id] = task
                lock.unlock()
                if Task.isCancelled { cancelPendingRPC(id: id) }
            }
        } onCancel: { [weak self] in
            self?.cancelPendingRPC(id: id)
        }
    }

    /// A wallet reply from SSE: find the ticket by id and resolve it. A rejection
    /// (code 300 et al.) is a TYPED WalletResponse.error, NOT a throw
    /// (contract).
    private func handleWalletResponse(json: String) {
        if let response = try? JSONDecoder().decode(WalletResponse.self, from: Data(json.utf8)) {
            resolvePendingRPC(id: Self.responseID(of: response), response)
            return
        }
        // A reply without `id` is adopted only when exactly one request is in
        // flight and none is retired; otherwise it is dropped.
        let soleID: String? = lock.withLock {
            pendingRPC.count == 1 && retiredRPCIDs.isEmpty ? pendingRPC.keys.first : nil
        }
        guard let soleID,
              let response = Self.decode(json: json, adoptingID: soleID) else { return }
        resolvePendingRPC(id: soleID, response)
    }

    private static func responseID(of response: WalletResponse) -> String {
        switch response {
        case .success(_, let id): return id
        case .error(_, _, let id): return id
        }
    }

    /// Re-decodes a frame that carries no `id` by inserting one and handing it to the
    /// same WalletResponse decoder — so every other wire tolerance (an object result,
    /// an error without a message, a numeric id) keeps applying, with no second copy
    /// of that logic. An `id` that is present but unusable is NOT repaired: absence is
    /// a wallet habit, a malformed value is corruption.
    private static func decode(json: String, adoptingID id: String) -> WalletResponse? {
        guard var object = (try? JSONSerialization.jsonObject(with: Data(json.utf8))) as? [String: Any],
              object["id"] == nil,
              object["result"] != nil || object["error"] != nil
        else { return nil }
        object["id"] = id
        guard let repaired = try? JSONSerialization.data(withJSONObject: object) else { return nil }
        return try? JSONDecoder().decode(WalletResponse.self, from: repaired)
    }

    /// A wallet answer for `id` — the only outcome that resolves a ticket with a
    /// response. Exactly one resume per ticket (same discipline as
    /// resolvePendingConnect): whoever removes the continuation resumes it.
    /// An answer for a retired id finds no ticket and settles the tombstone: the
    /// wallet has spoken for that request, so id-less adoption may resume. (An
    /// adopted id-less frame never reaches a retired id — adoption requires none.)
    private func resolvePendingRPC(id: String, _ response: WalletResponse) {
        let pending: CheckedContinuation<WalletResponse, Error>? = lock.withLock {
            pendingRPCTasks.removeValue(forKey: id)
            retiredRPCIDs.remove(id)
            return pendingRPC.removeValue(forKey: id)
        }
        pending?.resume(returning: response)
    }

    /// Ends every in-flight RPC with a typed error. A session boundary (disconnect,
    /// wallet-initiated disconnect, or a fresh connect) makes pending tickets
    /// unanswerable: their wallet session is gone and the request-id counter
    /// restarts at 1, so a later request would overwrite a live ticket and leak its
    /// continuation.
    private func failAllPendingRPC(_ error: Error) {
        lock.lock()
        let pending = pendingRPC
        let tasks = pendingRPCTasks
        pendingRPC = [:]
        pendingRPCTasks = [:]
        retiredRPCIDs = [] // the boundary ends those requests for good
        lock.unlock()
        for task in tasks.values { task.cancel() }
        for continuation in pending.values { continuation.resume(throwing: error) }
    }

    /// The error every ticket orphaned by a session boundary resolves with.
    private static var sessionEndedError: TonConnectError {
        .internalError(message: "session ended before the wallet replied")
    }

    private func cancelPendingRPC(id: String) {
        retirePendingRPC(id: id, CancellationError())
    }

    /// Ends a ticket locally — cancellation, or a POST that failed or was refused —
    /// with `error`. Local outcomes say nothing about what the bridge stored: a
    /// cancel cannot recall a delivered message, and a transport error or an error
    /// status does not prove the message never reached the bridge. So a ticket
    /// that ends here leaves a tombstone (see retiredRPCIDs). The ticket's removal
    /// and the tombstone happen under one lock, and a call that finds no ticket
    /// (a duplicate cancel, the cancelled POST's own completion) does nothing to
    /// the tombstones: only a wallet answer with that id or a session boundary
    /// clears one.
    private func retirePendingRPC(id: String, _ error: Error) {
        let (pending, task): (CheckedContinuation<WalletResponse, Error>?, NativeFetchTask?) = lock.withLock {
            let pending = pendingRPC.removeValue(forKey: id)
            if pending != nil { retiredRPCIDs.insert(id) }
            return (pending, pendingRPCTasks.removeValue(forKey: id))
        }
        task?.cancel()
        pending?.resume(throwing: error)
    }

    /// POST awaiting delivery to the bridge (not a wallet reply) — for disconnect.
    private func postToBridge(url: String, body: Data) async throws {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            fetch.post(url: url, body: body) { result in
                switch result {
                case .failure(let error):
                    continuation.resume(throwing: NativeErrorMapper.map(error))
                case .success(let response) where !response.ok:
                    continuation.resume(throwing: TonConnectError.network(
                        message: "bridge POST /message failed: \(response.status)"))
                case .success:
                    continuation.resume()
                }
            }
        }
    }

    private static func encodeJSON<T: Encodable>(_ value: T) throws -> String {
        String(decoding: try JSONEncoder().encode(value), as: UTF8.self)
    }

    // MARK: - connectUniversal (bridge race, first-writer-wins)

    /// QR connect: one client_id on several bridges; the first valid wallet reply
    /// wins. No wallet is opened on this device; the link is published via
    /// `.connectLinkGenerated`. Unreachable bridges keep retrying in the
    /// background. No overall timeout (JS SDK parity).
    public func connectUniversal(bridgeURLs: [String], items: [ConnectItem]) async throws -> ConnectEvent {
        guard !bridgeURLs.isEmpty else { // an empty list would never resolve
            throw TonConnectError.internalError(message: "connectUniversal requires at least one bridge URL")
        }
        let crypto = SessionCrypto() // one keypair/client_id for all bridges
        let link: URL
        do {
            link = try Self.buildConnectLink(universalLink: "tc://",
                                             manifestUrl: manifestUrl,
                                             sessionId: crypto.sessionId,
                                             items: items)
        } catch { throw NativeErrorMapper.map(error) }

        let (oldGateway, oldUniversal): (ReconnectGateway?, [ReconnectGateway]) = lock.withLock {
            let oldGateway = gateway
            gateway = nil
            let oldUniversal = universalGateways
            universalGateways = []
            sessionCrypto = crypto
            currentBridgeUrl = nil
            lastWalletEventId = nil
            universalWinner = nil
            universalBridgeURLs = bridgeURLs
            walletPublicKey = nil // the previous wallet's identity ends here (see connect)
            accountAddress = nil
            return (oldGateway, oldUniversal)
        }
        failAllPendingRPC(Self.sessionEndedError) // same session boundary as connect
        oldGateway?.close() // tear down the old, same as connect
        for stale in oldUniversal { stale.close() }

        eventContinuation.yield(.connectLinkGenerated(link)) // for QR; the opener is NOT called

        // Gateways start after the ticket is registered (same race as in connect):
        // the first bridge's synchronous frame must not outrun pendingConnect.
        return try await awaitConnectEvent(attempt: crypto.sessionId) { [self] in
            startUniversalGateways(bridgeURLs: bridgeURLs, clientId: crypto.sessionId)
        }
    }

    /// The race's gateway batch (connectUniversal + unpause during a pending race).
    private func startUniversalGateways(bridgeURLs: [String], clientId: String) {
        var opened: [(url: String, gateway: ReconnectGateway)] = []
        for bridgeUrl in bridgeURLs {
            let g = ReconnectGateway(bridgeUrl: bridgeUrl,
                                     clientId: clientId,
                                     sessionConfiguration: sessionConfiguration,
                                     clock: clock)
            opened.append((bridgeUrl, g))
        }
        // A batch may already be running (two wakes with no pause between);
        // close it before starting the new one.
        let stale: [ReconnectGateway] = lock.withLock {
            let stale = universalGateways
            universalGateways = opened.map(\.gateway)
            return stale
        }
        for old in stale { old.close() }
        for (bridgeUrl, g) in opened {
            g.onMessage = { [weak self, weak g] id, data in
                guard let g else { return }
                self?.handleUniversalIncoming(gateway: g, bridgeUrl: bridgeUrl, sseId: id, data: data)
            }
            g.start()
        }
    }

    /// First-writer-wins: the first gateway whose frame decrypts into a valid
    /// ConnectEvent.success wins; a frame that fails to decode does not. Before
    /// the winner is pinned any party that reaches a bridge can answer, so the
    /// bridge list is the list of parties trusted to answer; after it, every
    /// other key is refused.
    private func handleUniversalIncoming(gateway: ReconnectGateway, bridgeUrl: String,
                                         sseId: String?, data: String) {
        lock.lock()
        let crypto = sessionCrypto
        let winner = universalWinner
        lock.unlock()
        if let winner {
            // The window between winning and re-pointing onMessage: the WINNER's
            // frames are routed into the normal path; the rest are ignored.
            if gateway === winner { handleIncoming(sseId: sseId, data: data) }
            return
        }
        guard let crypto else { return }
        guard let incoming = try? RPCEnvelope.decodeIncoming(sseData: data, sessionCrypto: crypto),
              let connectEvent = try? JSONDecoder().decode(ConnectEvent.self,
                                                           from: Data(incoming.json.utf8)),
              case .success = connectEvent else {
            return // not a valid success — the race continues, this gateway keeps listening
        }

        lock.lock()
        guard universalWinner == nil else { lock.unlock(); return } // a single winner
        universalWinner = gateway
        currentBridgeUrl = bridgeUrl // the winning bridge is pinned in the session
        self.gateway = gateway // from here on it works as a regular connect (RPC/pause/wake)
        universalBridgeURLs = [] // race over — unpause takes the session path
        let losers = universalGateways.filter { $0 !== gateway }
        universalGateways = []
        lock.unlock()
        for loser in losers { loser.close() } // immediately: one subscription per client_id
        gateway.onMessage = { [weak self] id, frame in self?.handleIncoming(sseId: id, data: frame) }

        // Same path as a regular connect: monotonicity + persist + yield + resolve.
        handleConnectEvent(json: incoming.json, sseId: sseId, senderHex: incoming.senderPublicKeyHex)
    }

    // MARK: - app lifecycle

    private func subscribeToAppLifecycle() {
        #if canImport(UIKit)
        let center = NotificationCenter.default
        lifecycleObservers = [
            center.addObserver(forName: UIApplication.willResignActiveNotification,
                               object: nil, queue: .main) { [weak self] _ in
                self?.pause()
            },
            center.addObserver(forName: UIApplication.didBecomeActiveNotification,
                               object: nil, queue: .main) { [weak self] _ in
                self?.unpause()
            },
        ]
        #endif
    }

    /// Going to sleep — close the line: the regular gateway AND the universal-race batch.
    private func pause() {
        lock.lock()
        let g = gateway
        gateway = nil
        let universal = universalGateways
        universalGateways = []
        lock.unlock()
        g?.close()
        for u in universal { u.close() }
    }

    /// Waking up. Order matters: if connect is still PENDING, the session
    /// may not have reached the store yet — reopen from the CURRENT state
    /// (crypto/bridge or the race batch). Only an established session is restored
    /// from the store.
    private func unpause() {
        Task { [weak self] in
            guard let self else { return }
            let (crypto, bridgeUrl, hasPending, universalURLs) = self.lock.withLock {
                (self.sessionCrypto, self.currentBridgeUrl,
                 self.pendingConnect != nil, self.universalBridgeURLs)
            }

            if hasPending, let crypto {
                if !universalURLs.isEmpty {
                    self.startUniversalGateways(bridgeURLs: universalURLs, clientId: crypto.sessionId)
                } else if let bridgeUrl {
                    self.openGateway(bridgeUrl: bridgeUrl, clientId: crypto.sessionId, lastEventId: nil)
                }
                return
            }

            guard let session = try? await self.store.load(),
                  let savedBridge = session.bridgeUrl else { return }
            let active = self.lock.withLock { self.sessionCrypto != nil }
            guard active else { return }
            self.openGateway(bridgeUrl: savedBridge, clientId: session.sessionId,
                             lastEventId: session.lastEventId)
        }
    }

    /// Test seams: UIKit lifecycle notifications are unavailable in macOS unit tests.
    func pauseForTesting() { pause() }
    func wakeForTesting() { unpause() }
    /// The tombstones, and a second local cancel of the same id (what the
    /// `Task.isCancelled` check in performRPC does after onCancel already ran) —
    /// that ordering cannot be forced from outside the engine.
    var retiredRPCIDsForTesting: Set<String> { lock.withLock { retiredRPCIDs } }
    func cancelRPCForTesting(id: String) { cancelPendingRPC(id: id) }
}
