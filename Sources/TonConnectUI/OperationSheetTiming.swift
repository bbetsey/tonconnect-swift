import Foundation
import TonConnectCore

/// The operation sheet's waits: before it opens the wallet for a pending
/// operation, and before it dismisses a success. SwiftUI cancels them as soon
/// as the operation changes, and a cancelled wait does nothing more: what the
/// sheet shows by then belongs to another operation.
enum OperationSheetTiming {
    /// How long an engine that never reports `.requestSent` is waited for.
    static let requestSentCeiling: Duration = .seconds(5)
    static let requestSentPollInterval: Duration = .milliseconds(50)
    /// A short beat so the user can read the sheet before the jump.
    static let beatBeforeWallet: Duration = .milliseconds(400)
    /// How long a success stays: the morph (``SuccessMorph``) ends before it;
    /// the wave's glow and the last dots are still fading and leave with the sheet.
    static let successDisplay: Duration = .milliseconds(1800)

    /// Waits until the bridge has accepted the request: a wallet opened
    /// earlier can be left without it. Returns whether the wallet may be
    /// opened; `false` once the wait is cancelled.
    @MainActor
    static func waitToOpenWallet(isRequestSent: () -> Bool,
                                 ceiling: Duration = requestSentCeiling,
                                 beat: Duration = beatBeforeWallet) async -> Bool {
        let clock = ContinuousClock()
        let deadline = clock.now + ceiling
        do {
            while !isRequestSent(), clock.now < deadline {
                try await Task.sleep(for: requestSentPollInterval)
            }
            try await Task.sleep(for: beat)
        } catch {
            return false
        }
        return !Task.isCancelled
    }

    /// Clears a success once it has been shown for `delay`. An operation that
    /// has started in the meantime is left alone, also in the moment before
    /// SwiftUI cancels the wait.
    @MainActor
    static func clearSuccess(of tonConnect: TonConnect, after delay: Duration = successDisplay) async {
        do { try await Task.sleep(for: delay) } catch { return }
        guard !Task.isCancelled, case .success = tonConnect.operation else { return }
        tonConnect.clearOperation()
    }
}
