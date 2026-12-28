import Foundation
import Testing
import TonConnectCore
@testable import TonConnectUI

/// The operation sheet's waits: they act only on the operation they were
/// started for, and end at once when they are cancelled.
@MainActor
struct OperationSheetTimingTests {

    // MARK: - dismissing a success

    @Test func testClearSuccessClearsOperationAfterDelay() async throws {
        let facade = TonConnect(engine: AnsweringEngine(), autoRestore: false)
        try await sendTransaction(with: facade)
        #expect(facade.operation == .success(kind: .sendTransaction))

        await OperationSheetTiming.clearSuccess(of: facade, after: .milliseconds(10))
        #expect(facade.operation == nil)
    }

    @Test func testCancelledClearSuccessLeavesNextOperationPending() async throws {
        let facade = TonConnect(engine: AnsweringEngine(), autoRestore: false)
        try await sendTransaction(with: facade)
        let dismissal = Task { await OperationSheetTiming.clearSuccess(of: facade, after: .seconds(60)) }
        let next = await startUnansweredSignData(with: facade)

        dismissal.cancel()   // what SwiftUI does when the operation changes
        await dismissal.value
        #expect(facade.operation == .pending(kind: .signData))
        next.cancel()
        _ = await next.result
    }

    @Test func testClearSuccessLeavesNextOperationPendingWithoutCancellation() async throws {
        let facade = TonConnect(engine: AnsweringEngine(), autoRestore: false)
        try await sendTransaction(with: facade)
        let next = await startUnansweredSignData(with: facade)

        await OperationSheetTiming.clearSuccess(of: facade, after: .milliseconds(10))
        #expect(facade.operation == .pending(kind: .signData))
        next.cancel()
        _ = await next.result
    }

    // MARK: - opening the wallet

    @Test func testWaitToOpenWalletEndsOnceRequestIsSent() async {
        var polls = 0
        let mayOpen = await OperationSheetTiming.waitToOpenWallet(
            isRequestSent: { polls += 1; return polls == 3 }, ceiling: .seconds(60), beat: .zero)
        #expect(mayOpen)
        #expect(polls == 3)
    }

    @Test func testWaitToOpenWalletGivesUpWaitingAtCeiling() async {
        let mayOpen = await OperationSheetTiming.waitToOpenWallet(
            isRequestSent: { false }, ceiling: .milliseconds(20), beat: .zero)
        #expect(mayOpen)
    }

    /// A cancelled wait must not go on polling until the ceiling: each poll
    /// would return at once and keep the main actor busy.
    @Test func testCancelledWaitToOpenWalletStopsPollingAndDoesNotOpen() async {
        var polls = 0
        let wait = Task { @MainActor in
            await OperationSheetTiming.waitToOpenWallet(
                isRequestSent: { polls += 1; return false }, ceiling: .milliseconds(500), beat: .zero)
        }
        wait.cancel()
        #expect(await wait.value == false)
        #expect(polls <= 1)
    }

    // MARK: - helpers

    private func sendTransaction(with facade: TonConnect) async throws {
        _ = try await facade.sendTransaction(
            SendTransactionPayload(validUntil: nil, network: nil, from: nil, messages: []))
    }

    /// Returns once the request shows as pending.
    private func startUnansweredSignData(with facade: TonConnect) async -> Task<WalletResponse, Error> {
        let request = Task { try await facade.signData(.text(text: "probe", network: nil, from: nil)) }
        while facade.operation != .pending(kind: .signData) { await Task.yield() }
        return request
    }
}

/// Answers a transaction at once and never answers signData.
private final class AnsweringEngine: TonConnectEngine, @unchecked Sendable {
    let events = AsyncStream<TonConnectEvent> { _ in }

    func connect(source: WalletConnectionSource, items: [ConnectItem]) async throws -> ConnectEvent {
        throw CancellationError()
    }
    func connectUniversal(bridgeURLs: [String], items: [ConnectItem]) async throws -> ConnectEvent {
        throw CancellationError()
    }
    func restoreConnection() async throws {}
    func sendTransaction(_ payload: SendTransactionPayload) async throws -> WalletResponse {
        .success(result: "boc", id: "1")
    }
    func signData(_ payload: SignDataPayload) async throws -> WalletResponse {
        try await Task.sleep(for: .seconds(3600))
        throw CancellationError()
    }
    func disconnect() async throws {}
}
