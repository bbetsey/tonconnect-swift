import Foundation
import Testing
import TonConnectCore
import TonConnectTestSupport
@testable import TonConnectNativeEngine

/// This suite's isolated bridge: every /events stream stays open and silent.
private final class SupersedeFakeBridge: FakeBridgeURLProtocol {}

private final class NoopOpener: WalletOpener, @unchecked Sendable {
    func open(_ url: URL) {}
}

/// A second connect while the first one waits, against the real NativeEngine.
@MainActor
@Suite(.serialized) struct NativeSupersededConnectTests {

    private static let items: [ConnectItem] = [.tonAddress(network: nil)]

    /// Bounded condition wait (10s ceiling).
    private func waitUntil(_ condition: () -> Bool,
                           timeoutNanoseconds: UInt64 = 10_000_000_000) async -> Bool {
        let deadline = DispatchTime.now().uptimeNanoseconds + timeoutNanoseconds
        while DispatchTime.now().uptimeNanoseconds < deadline {
            if condition() { return true }
            try? await Task.sleep(nanoseconds: 10_000_000)
        }
        return condition()
    }

    private func makeEngine() -> NativeEngine {
        SupersedeFakeBridge.reset()
        var script = SupersedeFakeBridge.Script()
        script.keepEventsStreamOpen = true
        SupersedeFakeBridge.script = script
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [SupersedeFakeBridge.self]
        return NativeEngine(manifestUrl: "https://example.com/tonconnect-manifest.json",
                            storage: InMemoryStorage(), opener: NoopOpener(),
                            sessionConfiguration: config, clock: ManualReconnectClock())
    }

    /// A bridge host of its own per test, so a late request of an earlier test is not counted.
    private static func makeBridgeURL() -> String { "https://\(UUID().uuidString).supersede/bridge" }

    private static func source(_ bridgeUrl: String) -> WalletConnectionSource {
        WalletConnectionSource(universalLink: "https://wallet.supersede/tc", bridgeUrl: bridgeUrl)
    }

    /// How many connect attempts subscribed to this bridge: distinct client_ids on its /events.
    private func subscribedAttempts(_ bridgeUrl: String) -> Int {
        let host = URL(string: bridgeUrl)?.host
        let clientIDs = SupersedeFakeBridge.recordedRequestURLs
            .filter { $0.host == host && $0.path.contains("/events") }
            .compactMap { URLComponents(url: $0, resolvingAgainstBaseURL: false)?
                .queryItems?.first(where: { $0.name == "client_id" })?.value }
        return Set(clientIDs).count
    }

    // MARK: - engine

    @Test func testSecondConnectEndsFirstWithCancellationError() async {
        let engine = makeEngine()
        let bridge = Self.makeBridgeURL()
        let first = Task { try await engine.connect(source: Self.source(bridge), items: Self.items) }
        #expect(await waitUntil { subscribedAttempts(bridge) == 1 })
        let second = Task { try await engine.connect(source: Self.source(bridge), items: Self.items) }
        await #expect(throws: CancellationError.self) { try await first.value }
        second.cancel()
        _ = await second.result
    }

    @Test func testSecondUniversalConnectEndsFirstWithCancellationError() async {
        let engine = makeEngine()
        let bridge = Self.makeBridgeURL()
        let first = Task { try await engine.connectUniversal(bridgeURLs: [bridge], items: Self.items) }
        #expect(await waitUntil { subscribedAttempts(bridge) == 1 })
        let second = Task { try await engine.connectUniversal(bridgeURLs: [bridge], items: Self.items) }
        await #expect(throws: CancellationError.self) { try await first.value }
        second.cancel()
        _ = await second.result
    }

    // MARK: - facade over the engine

    @Test func testFacadeKeepsSecondConnectWhileFirstIsSuperseded() async {
        let engine = makeEngine()
        let bridge = Self.makeBridgeURL()
        let facade = TonConnect(engine: engine, autoRestore: false)
        let first = Task { try await facade.connect(source: Self.source(bridge), items: Self.items) }
        #expect(await waitUntil { subscribedAttempts(bridge) == 1 && facade.connectLink != nil })
        let firstLink = facade.connectLink
        let second = Task { try await facade.connect(source: Self.source(bridge), items: Self.items) }
        let firstResult = await first.result
        #expect(throws: CancellationError.self) { try firstResult.get() }
        #expect(await waitUntil { subscribedAttempts(bridge) == 2 })
        _ = await waitUntil { facade.connectLink != nil && facade.connectLink != firstLink }

        #expect(facade.state == .connecting)
        #expect(facade.connectLink != nil && facade.connectLink != firstLink)
        second.cancel()
        _ = await second.result
    }

    @Test func testFacadeKeepsSecondQRConnectWhileFirstIsSuperseded() async {
        let engine = makeEngine()
        let bridge = Self.makeBridgeURL()
        let facade = TonConnect(engine: engine, autoRestore: false)
        let first = Task { try await facade.connectWithQR(bridgeURLs: [bridge], items: Self.items) }
        #expect(await waitUntil { subscribedAttempts(bridge) == 1 && facade.connectLink != nil })
        let firstLink = facade.connectLink
        let second = Task { try await facade.connectWithQR(bridgeURLs: [bridge], items: Self.items) }
        let firstResult = await first.result
        #expect(throws: CancellationError.self) { try firstResult.get() }
        #expect(await waitUntil { subscribedAttempts(bridge) == 2 })
        _ = await waitUntil { facade.connectLink != nil && facade.connectLink != firstLink }

        #expect(facade.state == .connecting)
        #expect(facade.connectLink != nil && facade.connectLink != firstLink)
        second.cancel()
        _ = await second.result
    }
}
