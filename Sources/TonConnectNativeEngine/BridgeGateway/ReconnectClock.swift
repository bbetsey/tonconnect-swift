import Foundation

/// The reconnect layer's injectable clock, so cadence (2s/5s) and watchdog
/// tests run on virtual time. Injected through ReconnectGateway's init.
protocol ReconnectClock: Sendable {
    func sleep(seconds: Double) async throws
}

/// Production: a real Task.sleep.
struct SystemReconnectClock: ReconnectClock {
    func sleep(seconds: Double) async throws {
        try await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
    }
}

/// Test double on virtual time: sleep registers a deadline and suspends until
/// advance(by:) moves the clock past it. (Returning at once would make the
/// watchdog, which sleeps on the same clock, fire immediately and loop.)
/// requestedIntervals records the requested pauses, e.g. the [2, 5, 5] cadence.
final class ManualReconnectClock: ReconnectClock, @unchecked Sendable {
    private let lock = NSLock()
    private var now: Double = 0
    private var pending: [(deadline: Double, continuation: CheckedContinuation<Void, Error>)] = []
    private var intervals: [Double] = []

    var requestedIntervals: [Double] {
        lock.lock(); defer { lock.unlock() }; return intervals
    }

    func sleep(seconds: Double) async throws {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            lock.lock()
            intervals.append(seconds)
            pending.append((now + seconds, continuation))
            lock.unlock()
        }
    }

    /// Moves the clock forward and wakes every sleep whose deadline has arrived.
    func advance(by seconds: Double) {
        lock.lock()
        now += seconds
        let due = pending.filter { $0.deadline <= now }
        pending.removeAll { $0.deadline <= now }
        lock.unlock()
        for entry in due { entry.continuation.resume() }
    }
}
