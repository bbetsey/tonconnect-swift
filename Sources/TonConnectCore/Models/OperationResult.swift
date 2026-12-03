import Foundation

/// How one attempt at a send or sign request ended, as published on
/// ``TonConnect/operationResults``.
///
/// Every attempt that finishes is reported: the app's own call to
/// `sendTransaction` or `signData`, and each repeat started by
/// ``TonConnect/retryLastOperation()``. A retry's outcome, the BOC or the
/// signature included, is reported only here, because the app's original call
/// has already thrown.
public struct OperationResult: Sendable {
    /// Which request this attempt was.
    public let kind: OperationKind
    /// Exactly what the call returned or threw. A wallet's refusal is
    /// `.success(WalletResponse.error(...))`, as it is for the methods
    /// themselves; `.failure` carries what the call threw — a lost
    /// connection, a timeout, a cancellation.
    public let result: Result<WalletResponse, any Error>
    /// `true` when ``TonConnect/retryLastOperation()`` started this attempt,
    /// `false` when the app's own call did. A retry of a retry is `true` too.
    public let isRetry: Bool
}
