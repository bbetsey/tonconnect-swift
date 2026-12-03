import Foundation

/// Why a stream ended on the transport's own initiative — handed to `onError`.
public enum NativeEventSourceError: Error, Equatable, Sendable {
    /// The bridge answered GET /events with a status outside 200..<300. The body
    /// is not read: a 403 page is not an event stream, whatever it contains.
    case httpStatus(Int)
    /// The stream crossed one of the parser's ceilings (see ``SSEEventParser/Limits``).
    case limitExceeded(SSEEventParser.LimitViolation)
}

/// A low-level EventSource over a URLSession stream. It never reconnects on its
/// own: on a drop it calls onError, and the caller owns the reconnect policy
/// (so two layers never race to reconnect the same client_id).
public final class NativeEventSource: NSObject, @unchecked Sendable {
    /// Mirrors the browser EventSource readyState values, same numbering.
    public enum ReadyState: Int, Sendable { case connecting = 0, open = 1, closed = 2 }

    private let url: String
    private let lastEventId: String?
    private var parser = SSEEventParser()
    private var session: URLSession!
    private var task: URLSessionDataTask?
    private let stateLock = NSLock()
    private var _readyState: ReadyState = .connecting
    /// Test seam: tests inject a configuration with the fake's protocolClasses,
    /// since URLProtocol.registerClass does not reach sessions with a custom
    /// configuration.
    var sessionConfiguration: URLSessionConfiguration = .ephemeral

    /// The stream is open — set these before calling ``connect()``.
    public var onOpen: (() -> Void)?
    /// One parsed SSE event: the frame id (used as `last_event_id` on reconnect)
    /// and its data payload.
    public var onMessage: ((_ id: String?, _ data: String) -> Void)?
    /// The stream ended or failed. Reconnecting is the caller's decision.
    public var onError: ((Error?) -> Void)?
    /// Bytes arrived (including a heartbeat without `data:`, which the parser
    /// ignores per spec); feeds the reconnect layer's heartbeat watchdog.
    public var onRawData: ((Data) -> Void)?

    /// Thread-safe snapshot of the stream's state.
    public var readyState: ReadyState {
        stateLock.lock(); defer { stateLock.unlock() }; return _readyState
    }

    /// last_event_id is a QUERY parameter of GET /events (spec/bridge.md), not a header.
    /// sessionConfiguration — a seam for tests/debugging (the fake's protocolClasses).
    public init(url: String, lastEventId: String?,
                sessionConfiguration: URLSessionConfiguration = .ephemeral) {
        self.url = url
        self.lastEventId = lastEventId
        self.sessionConfiguration = sessionConfiguration
        super.init()
    }

    /// Opens the stream. Callbacks start firing on URLSession's delegate queue.
    public func connect() {
        var components = URLComponents(string: url)
        if let lastEventId = lastEventId, !lastEventId.isEmpty {
            var items = components?.queryItems ?? []
            items.append(URLQueryItem(name: "last_event_id", value: lastEventId))
            components?.queryItems = items
        }
        guard let resolved = components?.url else { fail(URLError(.badURL)); return }
        var request = URLRequest(url: resolved)
        request.setValue("text/event-stream", forHTTPHeaderField: "Accept")
        request.timeoutInterval = TimeInterval.infinity // the SSE stream is long-lived — no waiting timeout
        session = URLSession(configuration: sessionConfiguration, delegate: self, delegateQueue: nil)
        let task = session.dataTask(with: request)
        self.task = task
        setState(.connecting)
        task.resume()
    }

    /// Ends the stream and tears the session down. Idempotent.
    public func close() {
        setState(.closed)
        task?.cancel()
        session?.invalidateAndCancel()
    }

    private func setState(_ s: ReadyState) { stateLock.lock(); _readyState = s; stateLock.unlock() }
    private func fail(_ error: Error?) { setState(.closed); onError?(error) }
}

extension NativeEventSource: URLSessionDataDelegate {
    public func urlSession(_ s: URLSession, dataTask: URLSessionDataTask,
                           didReceive response: URLResponse,
                           completionHandler: @escaping (URLSession.ResponseDisposition) -> Void) {
        let code = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard (200..<300).contains(code) else {
            // The body of a refusal is not parsed: an `id:` in an error page must
            // not become the next last_event_id or re-arm the heartbeat watchdog.
            completionHandler(.cancel)
            fail(NativeEventSourceError.httpStatus(code))
            return
        }
        setState(.open)
        onOpen?()
        completionHandler(.allow)
    }
    public func urlSession(_ s: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
        guard readyState == .open else { return } // a body after a refusal or a close
        onRawData?(data) // "the stream sent something" — record BEFORE parsing
        for event in parser.consume(data) { onMessage?(event.id, event.data) }
        if let violation = parser.violation {
            // The parser is dead; so is the stream. Closing first: the completion
            // that follows the cancel must not be reported as a second error.
            setState(.closed)
            dataTask.cancel()
            onError?(NativeEventSourceError.limitExceeded(violation))
        }
    }
    public func urlSession(_ s: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        // The stream finished/dropped. NO reconnect — signal only.
        if readyState != .closed { fail(error) }
    }
}
