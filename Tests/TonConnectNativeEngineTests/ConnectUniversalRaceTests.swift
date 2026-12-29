import Foundation
import Testing
import TonConnectCore
import TonConnectTestSupport
@testable import TonConnectNativeEngine

/// The race fakes: every bridge gets ITS OWN subclass (per-class state, lesson
/// from 03-09) + a host filter in canInit — otherwise the first in protocolClasses
/// would grab every request.
private final class BridgeAFake: FakeBridgeURLProtocol {
    nonisolated(unsafe) static var failEventsConnection = false
    override class func canInit(with request: URLRequest) -> Bool {
        request.url?.host == "bridge-a.race" && super.canInit(with: request)
    }
    override func startLoading() {
        if Self.failEventsConnection, request.url?.path.contains("/events") == true {
            if let url = request.url { Self.recordedRequestURLs.append(url) }
            client?.urlProtocol(self, didFailWithError: URLError(.cannotConnectToHost))
            return
        }
        super.startLoading()
    }
}

private final class BridgeBFake: FakeBridgeURLProtocol {
    override class func canInit(with request: URLRequest) -> Bool {
        request.url?.host == "bridge-b.race" && super.canInit(with: request)
    }
}

private final class SpyOpener: WalletOpener, @unchecked Sendable {
    private let lock = NSLock()
    private var urls: [URL] = []
    func open(_ url: URL) { lock.lock(); urls.append(url); lock.unlock() }
    var openedURLs: [URL] { lock.lock(); defer { lock.unlock() }; return urls }
}

private final class EventCollector: @unchecked Sendable {
    private let lock = NSLock()
    private var items: [TonConnectEvent] = []
    func append(_ event: TonConnectEvent) { lock.lock(); items.append(event); lock.unlock() }
    var all: [TonConnectEvent] { lock.lock(); defer { lock.unlock() }; return items }
    var sawLinkGenerated: Bool {
        all.contains { if case .connectLinkGenerated = $0 { return true } else { return false } }
    }
}

/// A Swift wallet simulator (a second SessionCrypto, no JSContext).
private struct WalletSimulator {
    let crypto = SessionCrypto()
    var publicKeyHex: String { HexCoding.toHexString(crypto.keyPair.publicKey) }

    func frame(_ json: String, to clientIdHex: String) -> String {
        let clientKey = (try? HexCoding.hexToByteArray(clientIdHex)) ?? []
        let cipher = (try? crypto.encrypt(json, to: clientKey)) ?? []
        return "{\"from\":\"\(publicKeyHex)\",\"message\":\"\(Data(cipher).base64EncodedString())\"}"
    }

    func tamperedFrame(_ json: String, to clientIdHex: String) -> String {
        let clientKey = (try? HexCoding.hexToByteArray(clientIdHex)) ?? []
        var cipher = (try? crypto.encrypt(json, to: clientKey)) ?? []
        if !cipher.isEmpty { cipher[cipher.count - 1] ^= 0xFF }
        return "{\"from\":\"\(publicKeyHex)\",\"message\":\"\(Data(cipher).base64EncodedString())\"}"
    }

    /// The wallet's side: decrypt the body of our POST /message.
    func decryptRPCBody(_ base64Body: String, from clientIdHex: String) -> String? {
        guard let clientKey = try? HexCoding.hexToByteArray(clientIdHex),
              let data = Data(base64Encoded: base64Body) else { return nil }
        return try? crypto.decrypt(Array(data), from: clientKey)
    }
}

@Suite(.serialized) struct ConnectUniversalRaceTests {

    static let connectSuccessJSON = """
    {"event":"connect","id":1,"payload":{"items":[{"name":"ton_addr","address":"0:fake","network":"-3","publicKey":"deadbeef","walletStateInit":"te6ccFakeInit"}],"device":{"platform":"iphone","appName":"FakeWallet","appVersion":"1.0.0","maxProtocolVersion":2,"features":[{"name":"SendTransaction","maxMessages":4},{"name":"SignData","types":["text","binary","cell"]}]}}}
    """

    private static let bridgeAUrl = "https://bridge-a.race/bridge"
    private static let bridgeBUrl = "https://bridge-b.race/bridge"

    // MARK: - helpers

    /// Returns as soon as the condition holds. The ceiling is generous because
    /// a loaded CI simulator can take seconds to start a request.
    private func waitUntil(_ condition: @escaping @Sendable () -> Bool,
                           timeoutNanoseconds: UInt64 = 15_000_000_000) async -> Bool {
        let deadline = DispatchTime.now().uptimeNanoseconds + timeoutNanoseconds
        while DispatchTime.now().uptimeNanoseconds < deadline {
            if condition() { return true }
            try? await Task.sleep(nanoseconds: 10_000_000)
        }
        return condition()
    }

    /// The operation's result, or nil if it has not finished within the ceiling
    /// (it is cancelled then). A closed stream leaves an RPC waiting forever;
    /// this turns that into a failure instead of a hung run.
    private func within<T: Sendable>(_ nanoseconds: UInt64,
                                     _ operation: @escaping @Sendable () async throws -> T) async throws -> T? {
        try await withThrowingTaskGroup(of: T?.self) { group in
            group.addTask { try await operation() }
            group.addTask { try await Task.sleep(nanoseconds: nanoseconds); return nil }
            defer { group.cancelAll() }
            return try await group.next()!
        }
    }

    private func pollSession(_ store: NativeSessionStore,
                             until predicate: (NativeSession?) -> Bool) async -> NativeSession? {
        for _ in 0..<200 {
            let session = try? await store.load()
            if predicate(session) { return session }
            try? await Task.sleep(nanoseconds: 10_000_000)
        }
        return try? await store.load()
    }

    /// Both fakes: reset + keepEventsStreamOpen; the engine sees both hosts.
    private func makeEngine(storage: InMemoryStorage, opener: SpyOpener = SpyOpener(),
                            clock: ManualReconnectClock = ManualReconnectClock()) -> NativeEngine {
        for fake in [BridgeAFake.self, BridgeBFake.self] as [FakeBridgeURLProtocol.Type] {
            fake.reset()
            var script = fake.Script()
            script.keepEventsStreamOpen = true
            fake.script = script
        }
        BridgeAFake.failEventsConnection = false
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [BridgeAFake.self, BridgeBFake.self]
        // ManualReconnectClock: the watchdog/cadence tick only when a test advances it (determinism).
        return NativeEngine(manifestUrl: "https://example.com/tonconnect-manifest.json",
                            storage: storage, opener: opener, sessionConfiguration: config,
                            clock: clock)
    }

    private static func clientID(_ url: URL?) -> String? {
        url.flatMap { URLComponents(url: $0, resolvingAgainstBaseURL: false)?
            .queryItems?.first { $0.name == "client_id" }?.value }
    }

    /// The /events requests this fake has seen (the failing first attempt included).
    private static func eventsRequests(_ fake: FakeBridgeURLProtocol.Type) -> [URL] {
        fake.recordedRequestURLs.filter { $0.path.contains("/events") }
    }

    /// Both subscriptions are live — waited for BEFORE any bridge answers. A
    /// winner closes the losers at once, so an answer that outruns a loser's
    /// start leaves that loser with no request at all (its gateway is closed
    /// before `start()`, or its task is cancelled before the fake's
    /// `startLoading()`); a test that needs every bridge's request must not
    /// let anyone win until both are in.
    private func waitForBothStreams() async -> Bool {
        await waitUntil { BridgeAFake.liveEventStreamCount == 1 && BridgeBFake.liveEventStreamCount == 1 }
    }

    /// The wallet answers the pending connect through this fake's live stream,
    /// encrypted to the client_id the fake saw.
    private func answerConnect(through fake: FakeBridgeURLProtocol.Type, wallet: WalletSimulator) throws {
        let clientId = try #require(Self.clientID(Self.eventsRequests(fake).last))
        fake.pushFrame(id: "1", data: wallet.frame(Self.connectSuccessJSON, to: clientId))
    }

    /// A valid (or forged) connect-success on this fake's first subscription.
    private func installConnectProvider(on fake: FakeBridgeURLProtocol.Type,
                                        wallet: WalletSimulator, tampered: Bool = false) {
        fake.eventsFrameProvider = { url in
            guard let clientId = URLComponents(url: url, resolvingAgainstBaseURL: false)?
                .queryItems?.first(where: { $0.name == "client_id" })?.value else { return [] }
            let frame = tampered
                ? wallet.tamperedFrame(Self.connectSuccessJSON, to: clientId)
                : wallet.frame(Self.connectSuccessJSON, to: clientId)
            return [(id: "1", data: frame)]
        }
    }

    // MARK: - race

    @Test func testUniversalDoesNotOpenWalletOnThisDevice() async throws {
        let storage = InMemoryStorage()
        let opener = SpyOpener()
        let wallet = WalletSimulator()
        let engine = makeEngine(storage: storage, opener: opener)
        installConnectProvider(on: BridgeAFake.self, wallet: wallet)
        installConnectProvider(on: BridgeBFake.self, wallet: wallet)
        let collector = EventCollector()
        // The handle + cancel are mandatory: an unnamed Task would hold the engine
        // strongly forever (the stream finishes only in deinit — which would never come).
        let collectorTask = Task { for await event in engine.events { collector.append(event) } }
        defer { collectorTask.cancel() }

        let result = try await engine.connectUniversal(bridgeURLs: [Self.bridgeAUrl, Self.bridgeBUrl],
                                                       items: [.tonAddress(network: nil)])

        guard case .success = result else {
            Issue.record("expected success, got \(result)")
            return
        }
        #expect(opener.openedURLs.isEmpty) // the wallet is NOT opened 
        #expect(await waitUntil { collector.sawLinkGenerated }) // the link left for the QR
    }

    @Test func testFirstRespondingBridgeWinsAndClosesOthers() async throws {
        let storage = InMemoryStorage()
        let wallet = WalletSimulator()
        let engine = makeEngine(storage: storage)
        let race = Task {
            try await engine.connectUniversal(bridgeURLs: [Self.bridgeAUrl, Self.bridgeBUrl],
                                              items: [.tonAddress(network: nil)])
        }
        defer { race.cancel() }
        // B must be open before A answers: otherwise "B's stream is gone" would
        // hold without B ever having had one to close.
        try #require(await waitForBothStreams())
        try answerConnect(through: BridgeAFake.self, wallet: wallet) // only A answers; B stays silent

        guard case .success = try await race.value else {
            Issue.record("expected success")
            return
        }
        let store = NativeSessionStore(storage: storage)
        let session = await pollSession(store) { $0 != nil }
        #expect(session?.bridgeUrl == Self.bridgeAUrl) // the winner is pinned 
        // the losing gateway is closed: its live stream is taken down; the winner's stays
        #expect(await waitUntil { BridgeBFake.liveEventStreamCount == 0 })
        #expect(BridgeAFake.liveEventStreamCount == 1)
        _ = engine
    }

    @Test func testDeadBridgeDoesNotBlockUniversalConnect() async throws {
        let storage = InMemoryStorage()
        let wallet = WalletSimulator()
        let engine = makeEngine(storage: storage)
        BridgeAFake.failEventsConnection = true // A is dead (a network error)
        installConnectProvider(on: BridgeBFake.self, wallet: wallet)

        let result = try await engine.connectUniversal(bridgeURLs: [Self.bridgeAUrl, Self.bridgeBUrl],
                                                       items: [.tonAddress(network: nil)])

        guard case .success = result else {
            Issue.record("expected success despite dead bridge, got \(result)")
            return
        }
        let store = NativeSessionStore(storage: storage)
        let session = await pollSession(store) { $0 != nil }
        #expect(session?.bridgeUrl == Self.bridgeBUrl) // quiet degradation 
    }

    @Test func testCorruptedFirstResponderDoesNotWinRace() async throws {
        let storage = InMemoryStorage()
        let wallet = WalletSimulator()
        let engine = makeEngine(storage: storage)
        installConnectProvider(on: BridgeAFake.self, wallet: wallet, tampered: true) // a forgery
        installConnectProvider(on: BridgeBFake.self, wallet: wallet) // valid

        let result = try await engine.connectUniversal(bridgeURLs: [Self.bridgeAUrl, Self.bridgeBUrl],
                                                       items: [.tonAddress(network: nil)])

        guard case .success = result else {
            Issue.record("expected success from valid bridge, got \(result)")
            return
        }
        let store = NativeSessionStore(storage: storage)
        let session = await pollSession(store) { $0 != nil }
        #expect(session?.bridgeUrl == Self.bridgeBUrl) // the corrupted one did NOT win 
    }

    @Test func testAllGatewaysShareOneClientID() async throws {
        let storage = InMemoryStorage()
        let wallet = WalletSimulator()
        let engine = makeEngine(storage: storage)
        // Nobody answers until both bridges have their request: with a frame
        // ready at startLoading, the first bridge used to win and close the other
        // before its request existed (reproduced by delaying B's start).
        let race = Task {
            try await engine.connectUniversal(bridgeURLs: [Self.bridgeAUrl, Self.bridgeBUrl],
                                              items: [.tonAddress(network: nil)])
        }
        defer { race.cancel() }
        try #require(await waitForBothStreams())

        let idA = Self.clientID(Self.eventsRequests(BridgeAFake.self).first)
        let idB = Self.clientID(Self.eventsRequests(BridgeBFake.self).first)
        #expect(idA != nil)
        #expect(idA == idB) // one badge for every door

        // ...and it is the id the connection is made under.
        try answerConnect(through: BridgeAFake.self, wallet: wallet)
        guard case .success = try await race.value else {
            Issue.record("expected success")
            return
        }
        let session = await pollSession(NativeSessionStore(storage: storage)) { $0 != nil }
        #expect(session?.sessionId == idA)
        _ = engine
    }

    // MARK: - RPC over the winner (Task 1 smoke)

    @Test func testWinnerGatewayServesRPCAfterRace() async throws {
        let storage = InMemoryStorage()
        let wallet = WalletSimulator()
        let engine = makeEngine(storage: storage)
        BridgeAFake.failEventsConnection = true
        installConnectProvider(on: BridgeBFake.self, wallet: wallet)
        _ = try await engine.connectUniversal(bridgeURLs: [Self.bridgeAUrl, Self.bridgeBUrl],
                                              items: [.tonAddress(network: nil)])
        let store = NativeSessionStore(storage: storage)
        let session = await pollSession(store) { $0 != nil }
        let clientId = try #require(session?.sessionId)

        // The wallet: decrypt the POST, reply success with the same id as an SSE frame
        BridgeBFake.messageHandler = { _, body in
            guard let decrypted = wallet.decryptRPCBody(body, from: clientId),
                  let data = decrypted.data(using: .utf8),
                  let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let id = object["id"] as? String else { return }
            let responseJSON = "{\"result\":\"boc-fake\",\"id\":\"\(id)\"}"
            BridgeBFake.pushFrame(id: "10", data: wallet.frame(responseJSON, to: clientId))
        }

        let response = try await engine.sendTransaction(
            SendTransactionPayload(validUntil: nil, network: nil, from: nil, messages: []))

        guard case .success(let result, let id) = response else {
            Issue.record("expected WalletResponse.success, got \(response)")
            return
        }
        #expect(result == "boc-fake")
        #expect(id == "1") // the new session's first RPC — the monotonic counter from the store
    }

    // MARK: - upstream sdk 5.0.2 (61690d94): a retried bridge that wins keeps its stream

    /// Upstream bug: the retry of a bridge's failed first attempt closed any
    /// bridge no longer in the pending list — including the one the wallet had
    /// just answered through — and nothing reopened it. Here the retry lives in
    /// the gateway itself and only checks that gateway's own `isClosed`; the
    /// engine closes losers, never the winner. This pins that: after the win, no
    /// reconnect is scheduled, the stream stays the one the retry opened, and RPC
    /// works over it.
    @Test func testBridgeThatWinsAfterAFailedFirstAttemptKeepsItsStream() async throws {
        let storage = InMemoryStorage()
        let wallet = WalletSimulator()
        let clock = ManualReconnectClock()
        let engine = makeEngine(storage: storage, clock: clock)
        BridgeAFake.failEventsConnection = true // A's first /events attempt fails
        let race = Task {
            try await engine.connectUniversal(bridgeURLs: [Self.bridgeAUrl, Self.bridgeBUrl],
                                              items: [.tonAddress(network: nil)])
        }
        defer { race.cancel() }

        // A's retry is scheduled (the 2s step), B is open and silent.
        try #require(await waitUntil {
            clock.requestedIntervals.contains(2.0) && BridgeBFake.liveEventStreamCount == 1
        })
        BridgeAFake.failEventsConnection = false
        clock.advance(by: 2) // the retry runs and opens A's stream
        try #require(await waitUntil { BridgeAFake.liveEventStreamCount == 1 })
        #expect(Self.eventsRequests(BridgeAFake.self).count == 2) // the failed attempt + the retry

        // The wallet answers through A's retried stream: A wins.
        try answerConnect(through: BridgeAFake.self, wallet: wallet)
        guard case .success = try await race.value else {
            Issue.record("expected success through the retried bridge")
            return
        }
        let store = NativeSessionStore(storage: storage)
        let session = await pollSession(store) { $0 != nil }
        #expect(session?.bridgeUrl == Self.bridgeAUrl)
        let clientId = try #require(session?.sessionId)
        #expect(await waitUntil { BridgeBFake.liveEventStreamCount == 0 }) // the loser is closed

        // More than one full reconnect interval (2s, then 5s) passes. Every
        // reconnect goes through this clock, so a retry left pending by the
        // failed attempt would run here; the watchdog (30s) stays far off.
        clock.advance(by: 2)
        clock.advance(by: 5)

        // RPC round-trip over A: the wallet decrypts the POST and answers on A's stream.
        BridgeAFake.messageHandler = { _, body in
            guard let decrypted = wallet.decryptRPCBody(body, from: clientId),
                  let data = decrypted.data(using: .utf8),
                  let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let id = object["id"] as? String else { return }
            let responseJSON = "{\"result\":\"boc-fake\",\"id\":\"\(id)\"}"
            BridgeAFake.pushFrame(id: "10", data: wallet.frame(responseJSON, to: clientId))
        }
        let response = try await within(2_000_000_000) {
            try await engine.sendTransaction(
                SendTransactionPayload(validUntil: nil, network: nil, from: nil, messages: []))
        }
        guard case .success(let result, _) = try #require(response, "no answer over A: its stream is gone") else {
            Issue.record("expected WalletResponse.success, got \(String(describing: response))")
            return
        }
        #expect(result == "boc-fake")

        // Still the very stream the retry opened: exactly one live stream on A,
        // no further /events request, and no reconnect requested after the first 2s step.
        #expect(BridgeAFake.liveEventStreamCount == 1)
        #expect(BridgeBFake.liveEventStreamCount == 0)
        #expect(Self.eventsRequests(BridgeAFake.self).count == 2)
        #expect(clock.requestedIntervals.filter { $0 < 30 } == [2.0])
        _ = engine
    }

    // MARK: - code-review fix 

    @Test func testSecondUniversalConnectClosesPreviousGatewayPack() async throws {
        let storage = InMemoryStorage()
        let wallet = WalletSimulator()
        let engine = makeEngine(storage: storage)

        // The first race hangs: both bridges are silent (streams open)
        let firstAttempt = Task {
            try? await engine.connectUniversal(bridgeURLs: [Self.bridgeAUrl, Self.bridgeBUrl],
                                               items: [.tonAddress(network: nil)])
        }
        #expect(await waitUntil {
            BridgeAFake.liveEventStreamCount == 1 && BridgeBFake.liveEventStreamCount == 1
        })

        // The second race: the old batch must close ; now B answers
        installConnectProvider(on: BridgeBFake.self, wallet: wallet)
        let result = try await engine.connectUniversal(bridgeURLs: [Self.bridgeAUrl, Self.bridgeBUrl],
                                                       items: [.tonAddress(network: nil)])
        guard case .success = result else {
            Issue.record("expected success from second race, got \(result)")
            return
        }
        // the old A/B are closed by the 2nd race's start, the new A is closed as the loser
        #expect(await waitUntil {
            BridgeAFake.liveEventStreamCount == 0 && BridgeBFake.liveEventStreamCount == 1
        })
        firstAttempt.cancel()
    }
}
