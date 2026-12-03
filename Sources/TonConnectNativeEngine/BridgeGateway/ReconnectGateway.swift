import Foundation
import TonConnectTransport

/// Reconnect layer on top of NativeEventSource, which never reconnects itself:
/// the whole reconnect policy lives here.
///
/// Exactly one live source under the lock. Every reconnect trigger (transport
/// onError, heartbeat watchdog) goes through openSource(), which closes the
/// current stream before creating a new one, so a client_id never has two live
/// SSE streams.
///
/// Cadence: first pause 2s, every following one 5s, indefinitely until closed;
/// a successful onOpen resets the step. (The JS SDK uses a flat 2s for SSE
/// reconnect; the delay is not observable by the wallet or the bridge.)
///
/// An unreachable host is retried on the cadence, always with a real pause and
/// without logging; session and event ids are never printed.
final class ReconnectGateway: @unchecked Sendable {

    private let bridgeUrl: String
    private let clientId: String
    private let sessionConfiguration: URLSessionConfiguration
    private let clock: any ReconnectClock
    /// Watchdog threshold, 30s by default. Neither the spec nor the SDK
    /// documents the bridge's heartbeat interval.
    private let heartbeatTimeout: TimeInterval

    /// Exposed to the engine: parsed events and the stream-open signal.
    var onMessage: ((_ id: String?, _ data: String) -> Void)?
    var onOpen: (() -> Void)?

    private let lock = NSLock()
    private var source: NativeEventSource?
    private var lastEventId: String?
    private var reconnectStep = 0
    private var reconnectPending = false
    private var isClosed = false
    /// The watchdog's generation: every reset issues a new one; only the timer
    /// holding the current one fires.
    private var watchdogGeneration = 0

    init(bridgeUrl: String,
         clientId: String,
         initialLastEventId: String? = nil,
         sessionConfiguration: URLSessionConfiguration = .ephemeral,
         clock: any ReconnectClock = SystemReconnectClock(),
         heartbeatTimeout: TimeInterval = 30) {
        self.bridgeUrl = bridgeUrl
        self.clientId = clientId
        self.sessionConfiguration = sessionConfiguration
        self.clock = clock
        self.heartbeatTimeout = heartbeatTimeout
        self.lastEventId = initialLastEventId // restore/wake resume from the saved frame
    }

    func start() { openSource() }

    func close() {
        lock.lock()
        isClosed = true
        watchdogGeneration += 1 // silence the watchdog
        let current = source
        source = nil
        lock.unlock()
        current?.close()
    }

    // MARK: - single resource manager

    /// The only place an SSE stream is created: the old one is closed, then the
    /// new one connected. last_event_id goes through the source's init, not
    /// through eventsURL.
    private func openSource() {
        lock.lock()
        if isClosed { lock.unlock(); return }
        let old = source
        source = nil
        let url = RPCEnvelope.eventsURL(bridgeUrl: bridgeUrl, clientId: clientId, lastEventId: nil)
        let next = NativeEventSource(url: url,
                                     lastEventId: lastEventId,
                                     sessionConfiguration: sessionConfiguration)
        next.onOpen = { [weak self] in self?.handleOpen() }
        next.onMessage = { [weak self] id, data in self?.handleMessage(id: id, data: data) }
        next.onRawData = { [weak self] _ in self?.resetWatchdog() } // any bytes
        next.onError = { [weak self] _ in self?.scheduleReconnect() } // quiet, no logging
        source = next
        lock.unlock()
        old?.close()
        next.connect()
    }

    private func handleOpen() {
        lock.lock()
        reconnectStep = 0 // a successful open resets the cadence
        lock.unlock()
        resetWatchdog()
        onOpen?()
    }

    private func handleMessage(id: String?, data: String) {
        lock.lock()
        if let id { lastEventId = id } // the next reconnect resumes from this frame
        lock.unlock()
        resetWatchdog()
        onMessage?(id, data)
    }

    // MARK: - reconnect cadence

    private func scheduleReconnect() {
        lock.lock()
        guard !isClosed, !reconnectPending else { lock.unlock(); return }
        reconnectPending = true // single-flight: watchdog+onError do not duplicate
        let delay = reconnectStep == 0 ? 2.0 : 5.0
        reconnectStep += 1
        lock.unlock()
        Task { [weak self] in
            guard let self else { return }
            try? await self.clock.sleep(seconds: delay)
            self.lock.withLock { self.reconnectPending = false }
            self.openSource() // re-checks isClosed under the lock itself
        }
    }

    // MARK: - heartbeat watchdog

    /// Re-arms the watchdog on any stream activity: open, an event, raw bytes
    /// (a heartbeat without `data:` produces no event but does send bytes).
    private func resetWatchdog() {
        lock.lock()
        guard !isClosed else { lock.unlock(); return }
        watchdogGeneration += 1
        let generation = watchdogGeneration
        lock.unlock()
        Task { [weak self] in
            guard let self else { return }
            try? await self.clock.sleep(seconds: self.heartbeatTimeout)
            let stale = self.lock.withLock {
                generation != self.watchdogGeneration || self.isClosed
            }
            // Silence beyond the threshold means a dead connection URLSession
            // does not report (e.g. a NAT timeout): treated like onError.
            if !stale { self.scheduleReconnect() }
        }
    }
}
