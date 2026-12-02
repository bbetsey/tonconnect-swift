import Combine
import Foundation
import Testing
import TonConnectCore
import TonConnectConformance

/// `operationResults`: every finished send/sign attempt is published, the app's
/// own calls and the repeats started by `retryLastOperation()` alike.
@MainActor
struct OperationResultsTests {

    private func makePayload() -> SendTransactionPayload {
        SendTransactionPayload(validUntil: nil, network: nil, from: nil, messages: [])
    }

    /// A retry runs in a detached Task, so a test polls for the outcome it waits for.
    private func waitUntil(_ condition: () -> Bool) async {
        for _ in 0..<200 where !condition() {
            try? await Task.sleep(nanoseconds: 5_000_000)   // ceiling: 1s
        }
    }

    // MARK: - first attempt

    @Test func testFirstAttemptSuccessIsPublishedWithIsRetryFalse() async throws {
        let facade = TonConnect(engine: FakeEngine(), autoRestore: false)
        let recorder = ResultRecorder(facade)
        let response = try await facade.sendTransaction(makePayload())

        #expect(recorder.results.count == 1)
        let outcome = try #require(recorder.results.first)
        #expect(outcome.kind == .sendTransaction)
        #expect(outcome.isRetry == false)
        #expect(outcome.response == response)
    }

    @Test func testNetworkErrorIsPublishedAsFailureWithIsRetryFalse() async throws {
        let facade = TonConnect(engine: FlakyEngine(failures: 1), autoRestore: false)
        let recorder = ResultRecorder(facade)
        await #expect(throws: TonConnectError.network(message: "bridge unreachable")) {
            _ = try await facade.sendTransaction(makePayload())
        }

        #expect(recorder.results.count == 1)
        let outcome = try #require(recorder.results.first)
        #expect(outcome.isRetry == false)
        #expect(outcome.error as? TonConnectError == .network(message: "bridge unreachable"))
    }

    /// The contract of the methods holds here too: a refusal is an answer, not
    /// a thrown error, so it arrives as `.success(.error)`.
    @Test func testWalletDeclineIsPublishedAsSuccessWithErrorResponse() async throws {
        // FakeEngine's default canned reply for signData is .error(userDeclined)
        let facade = TonConnect(engine: FakeEngine(), autoRestore: false)
        let recorder = ResultRecorder(facade)
        _ = try await facade.signData(.text(text: "probe", network: nil, from: nil))

        let outcome = try #require(recorder.results.first)
        #expect(outcome.response == .error(code: .userDeclined, message: "user declined", id: "2"))
        #expect(outcome.error == nil)
    }

    @Test func testSignDataResultCarriesSignDataKind() async throws {
        let engine = FakeEngine(cannedSignDataResponse: .success(result: "{\"signature\":\"c2ln\"}", id: "3"))
        let facade = TonConnect(engine: engine, autoRestore: false)
        let recorder = ResultRecorder(facade)
        _ = try await facade.signData(.text(text: "probe", network: nil, from: nil))

        let outcome = try #require(recorder.results.first)
        #expect(outcome.kind == .signData)
        #expect(outcome.response == .success(result: "{\"signature\":\"c2ln\"}", id: "3"))
    }

    // MARK: - retry

    /// The reason the stream exists: the app's call already threw, and the
    /// retry's answer — the BOC here — has to reach the app somewhere.
    @Test func testRetryAfterNetworkErrorPublishesEngineResponseWithIsRetryTrue() async throws {
        let engine = FlakyEngine(failures: 1)
        let facade = TonConnect(engine: engine, autoRestore: false)
        let recorder = ResultRecorder(facade)
        _ = try? await facade.sendTransaction(makePayload())

        facade.retryLastOperation()
        await waitUntil { recorder.results.count == 2 }

        #expect(recorder.results.count == 2)
        let retry = try #require(recorder.results.last)
        #expect(retry.kind == .sendTransaction)
        #expect(retry.isRetry == true)
        #expect(retry.response == engine.cannedResponse)
    }

    @Test func testRetryOfRetryIsMarkedAsRetry() async throws {
        let facade = TonConnect(engine: FlakyEngine(failures: 2), autoRestore: false)
        let recorder = ResultRecorder(facade)
        _ = try? await facade.sendTransaction(makePayload())

        facade.retryLastOperation()
        await waitUntil { recorder.results.count == 2 }
        facade.retryLastOperation()
        await waitUntil { recorder.results.count == 3 }

        #expect(recorder.results.map(\.isRetry) == [false, true, true])
        #expect(recorder.results[1].error != nil, "the first retry failed again")
        #expect(recorder.results[2].response != nil, "the second retry got an answer")
    }

    // MARK: - ordering

    /// A subscriber that reads `operation` sees the status of the attempt it
    /// was told about, not the one before it.
    @Test func testOperationIsAlreadyUpdatedWhenResultArrives() async throws {
        let facade = TonConnect(engine: FlakyEngine(failures: 1), autoRestore: false)
        let recorder = ResultRecorder(facade)
        _ = try? await facade.sendTransaction(makePayload())
        facade.retryLastOperation()
        await waitUntil { recorder.results.count == 2 }

        #expect(recorder.operations.count == 2)
        guard case .networkProblem = recorder.operations.first else {
            Issue.record("expected networkProblem at the first result, got \(String(describing: recorder.operations.first))")
            return
        }
        #expect(recorder.operations.last == .success(kind: .sendTransaction))
    }
}

/// Records every published outcome and, at the moment it arrives, what the
/// facade's `operation` reads.
@MainActor
private final class ResultRecorder {
    private(set) var results: [OperationResult] = []
    private(set) var operations: [OperationState?] = []
    private var subscription: AnyCancellable?

    init(_ facade: TonConnect) {
        subscription = facade.operationResults.sink { [weak self, weak facade] outcome in
            self?.results.append(outcome)
            self?.operations.append(facade?.operation)
        }
    }
}

private extension OperationResult {
    var response: WalletResponse? { try? result.get() }
    var error: (any Error)? {
        if case .failure(let error) = result { return error }
        return nil
    }
}

/// An engine whose first `failures` send/sign calls throw a network error and
/// every later one answers with a canned success — a connection problem that
/// a retry gets past.
final class FlakyEngine: TonConnectEngine, @unchecked Sendable {
    let events: AsyncStream<TonConnectEvent>
    let cannedResponse = WalletResponse.success(result: "te6ccRetriedBoc", id: "7")
    private let lock = NSLock()
    private var failuresLeft: Int

    init(failures: Int) {
        self.failuresLeft = failures
        self.events = AsyncStream { _ in }
    }

    private func answer() throws -> WalletResponse {
        let fails: Bool = lock.withLock {
            guard failuresLeft > 0 else { return false }
            failuresLeft -= 1
            return true
        }
        if fails { throw TonConnectError.network(message: "bridge unreachable") }
        return cannedResponse
    }

    func connect(source: WalletConnectionSource, items: [ConnectItem]) async throws -> ConnectEvent {
        throw TonConnectError.network(message: "not used")
    }
    func connectUniversal(bridgeURLs: [String], items: [ConnectItem]) async throws -> ConnectEvent {
        throw TonConnectError.network(message: "not used")
    }
    func restoreConnection() async throws {
        throw TonConnectError.decodeFailure("no saved session to restore")
    }
    func sendTransaction(_ payload: SendTransactionPayload) async throws -> WalletResponse {
        try answer()
    }
    func signData(_ payload: SignDataPayload) async throws -> WalletResponse {
        try answer()
    }
    func disconnect() async throws {}
}
