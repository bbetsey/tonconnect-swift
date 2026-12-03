import Foundation
import Testing
import TonConnectCore

/// A second connect started while the first one waits: the engine ends the
/// first with CancellationError, the way NativeEngine settles a superseded ticket.
@MainActor
struct SupersededConnectTests {

    private static let source = WalletConnectionSource(universalLink: "u", bridgeUrl: "b")
    private static let items: [ConnectItem] = [.tonAddress(network: nil)]

    /// A polling wait with an iteration ceiling — no fixed sleep.
    private func waitUntil(_ condition: () -> Bool, iterations: Int = 100) async {
        for _ in 0..<iterations where !condition() {
            try? await Task.sleep(nanoseconds: 5_000_000) // 5ms
        }
    }

    @Test func testSupersededConnectThrowsWhileNewerStaysConnectingWithItsLink() async {
        let engine = SupersedingEngine()
        let facade = TonConnect(engine: engine, autoRestore: false)
        let first = Task { try await facade.connect(source: Self.source, items: Self.items) }
        await waitUntil { engine.attempts == 1 && facade.connectLink != nil }
        let second = Task { try await facade.connect(source: Self.source, items: Self.items) }
        await #expect(throws: CancellationError.self) { try await first.value }
        await waitUntil { engine.attempts == 2 && facade.connectLink == SupersedingEngine.link(2) }

        #expect(facade.state == .connecting)
        #expect(facade.connectLink == SupersedingEngine.link(2))
        second.cancel()
    }

    @Test func testSupersededQRConnectThrowsWhileNewerStaysConnectingWithItsLink() async {
        let engine = SupersedingEngine()
        let facade = TonConnect(engine: engine, autoRestore: false)
        let first = Task { try await facade.connectWithQR(bridgeURLs: ["b"], items: Self.items) }
        await waitUntil { engine.attempts == 1 && facade.connectLink != nil }
        let second = Task { try await facade.connectWithQR(bridgeURLs: ["b"], items: Self.items) }
        await #expect(throws: CancellationError.self) { try await first.value }
        await waitUntil { engine.attempts == 2 && facade.connectLink == SupersedingEngine.link(2) }

        #expect(facade.state == .connecting)
        #expect(facade.connectLink == SupersedingEngine.link(2))
        second.cancel()
    }

    @Test func testLatestConnectFailingResetsStateAndLink() async {
        let engine = SupersedingEngine()
        let facade = TonConnect(engine: engine, autoRestore: false)
        let first = Task { try await facade.connect(source: Self.source, items: Self.items) }
        await waitUntil { engine.attempts == 1 && facade.connectLink != nil }
        let second = Task { try await facade.connect(source: Self.source, items: Self.items) }
        _ = await first.result
        await waitUntil { engine.attempts == 2 && facade.connectLink == SupersedingEngine.link(2) }

        second.cancel()
        await #expect(throws: CancellationError.self) { try await second.value }
        #expect(facade.state == .disconnected)
        #expect(facade.connectLink == nil)
    }

    @Test func testDisconnectDuringPendingConnectEndsDisconnected() async throws {
        let engine = SupersedingEngine()
        let facade = TonConnect(engine: engine, autoRestore: false)
        let pending = Task { try await facade.connect(source: Self.source, items: Self.items) }
        await waitUntil { engine.attempts == 1 && facade.connectLink != nil }

        try await facade.disconnect()
        #expect(facade.state == .disconnected)
        #expect(facade.connectLink == nil)

        pending.cancel()
        await #expect(throws: CancellationError.self) { try await pending.value }
        #expect(facade.state == .disconnected)
        #expect(facade.connectLink == nil)
    }
}

/// An engine with one pending connect ticket. A new connect publishes its link,
/// then resumes the previous ticket with CancellationError (NativeEngine's order).
/// A cancelled caller's ticket is resumed with CancellationError too.
final class SupersedingEngine: TonConnectEngine, @unchecked Sendable {
    let events: AsyncStream<TonConnectEvent>
    private let continuation: AsyncStream<TonConnectEvent>.Continuation
    private let lock = NSLock()
    private var _attempts = 0
    private var pending: (attempt: Int, continuation: CheckedContinuation<ConnectEvent, Error>)?

    var attempts: Int { lock.withLock { _attempts } }

    static func link(_ attempt: Int) -> URL { URL(string: "tc://attempt-\(attempt)")! }

    init() {
        var continuation: AsyncStream<TonConnectEvent>.Continuation!
        self.events = AsyncStream { continuation = $0 }
        self.continuation = continuation
    }

    private func waitForWallet() async throws -> ConnectEvent {
        let attempt = lock.withLock { _attempts += 1; return _attempts }
        continuation.yield(.connectLinkGenerated(Self.link(attempt)))
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { ticket in
                let previous = lock.withLock {
                    let previous = pending
                    pending = (attempt, ticket)
                    return previous
                }
                previous?.continuation.resume(throwing: CancellationError())
                if Task.isCancelled { cancel(attempt) }
            }
        } onCancel: {
            cancel(attempt)
        }
    }

    private func cancel(_ attempt: Int) {
        let mine = lock.withLock { () -> CheckedContinuation<ConnectEvent, Error>? in
            guard let current = pending, current.attempt == attempt else { return nil }
            pending = nil
            return current.continuation
        }
        mine?.resume(throwing: CancellationError())
    }

    func connect(source: WalletConnectionSource, items: [ConnectItem]) async throws -> ConnectEvent {
        try await waitForWallet()
    }
    func connectUniversal(bridgeURLs: [String], items: [ConnectItem]) async throws -> ConnectEvent {
        try await waitForWallet()
    }
    func restoreConnection() async throws {
        throw TonConnectError.decodeFailure("no saved session to restore")
    }
    func sendTransaction(_ payload: SendTransactionPayload) async throws -> WalletResponse {
        throw TonConnectError.network(message: "not used")
    }
    func signData(_ payload: SignDataPayload) async throws -> WalletResponse {
        throw TonConnectError.network(message: "not used")
    }
    func disconnect() async throws {}
}
