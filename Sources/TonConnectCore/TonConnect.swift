import Foundation
import Combine

/// The public TON Connect facade over an injected TonConnectEngine.
/// Exposes a single observable `state`; restores a stored session on creation
/// unless `autoRestore` is false. Methods are Task-cancellable; every wallet
/// round trip also takes an optional `timeout:`, nil by default (no deadline).
@MainActor
public final class TonConnect: ObservableObject {
    @Published public private(set) var state: ConnectionState = .disconnected
    /// Observable state of the current send/sign operation. nil — no operation.
    @Published public private(set) var operation: OperationState? = nil
    /// True once the current operation's request reached the bridge. The UI must
    /// not wake the wallet before this (SDK parity: onRequestSent).
    @Published public private(set) var isOperationRequestSent = false
    /// The connect link of the current connection attempt (for QR). nil outside a connect.
    @Published public private(set) var connectLink: URL? = nil
    /// The connected wallet's app name (DeviceInfo.appName from the reply) — for the UI.
    @Published public private(set) var connectedWalletName: String? = nil
    private var lastOperation: (@Sendable () async -> Void)? = nil
    /// Numbers connect attempts; only the latest one writes the outcome.
    private var connectAttempt = 0
    private let operationResultsSubject = PassthroughSubject<OperationResult, Never>()

    /// The outcome of every send and sign attempt that finishes — the app's own
    /// calls (`isRetry == false`) and each repeat started by
    /// ``retryLastOperation()`` (`isRetry == true`).
    ///
    /// A retry is the reason to subscribe: by the time it runs, the call that
    /// failed has already thrown, so this stream is the only place where a
    /// retry's ``WalletResponse`` — the BOC of a sent transaction, the signature
    /// of signed data — reaches the app. The app's own calls are published too,
    /// so one subscriber can see every attempt; filter on
    /// ``OperationResult/isRetry`` to avoid handling a first attempt twice.
    ///
    /// Values are sent on the main actor, after ``operation`` has taken the new
    /// status and before the call returns or throws. Nothing is buffered: an
    /// outcome that finishes while nobody is subscribed is not replayed.
    ///
    /// ```swift
    /// .onReceive(tonConnect.operationResults) { outcome in
    ///     guard outcome.isRetry, case .success(let response) = outcome.result else { return }
    ///     handle(response)
    /// }
    /// ```
    public var operationResults: AnyPublisher<OperationResult, Never> {
        operationResultsSubject.eraseToAnyPublisher()
    }

    /// Shorthand for `state`: is a wallet connected right now?
    public var isConnected: Bool { state.isConnected }
    /// The connected wallet's account, or nil when there is no live session.
    public var account: Account? { state.account }
    /// Where the wallet should send the user after approving or rejecting a
    /// request. Note that on iOS a wallet is free to ignore this.
    public let returnStrategy: ReturnStrategy
    /// Whether the UI opens the wallet itself once the bridge has accepted a
    /// request (SDK parity: onRequestSent). Turn off for wallets that mishandle a
    /// wake without a payload; the request still reaches the wallet over the
    /// bridge.
    public let opensWalletAutomatically: Bool

    private let engine: any TonConnectEngine
    private var eventTask: Task<Void, Never>?

    /// Builds the facade around an engine.
    ///
    /// - Parameters:
    ///   - engine: the protocol implementation to drive. `TonConnectSDK` offers
    ///     `init(manifestUrl:)`, which builds the default engine for you.
    ///   - returnStrategy: where a wallet should return the user after a request.
    ///   - autoRestore: restore a stored session on creation (the default). Turn
    ///     it off in tests and previews, where a live session is not wanted.
    ///   - opensWalletAutomatically: whether the UI jumps into the wallet itself
    ///     once the bridge has accepted a request.
    public init(
        engine: any TonConnectEngine,
        returnStrategy: ReturnStrategy = .back,
        autoRestore: Bool = true,
        opensWalletAutomatically: Bool = true
    ) {
        self.engine = engine
        self.returnStrategy = returnStrategy
        self.opensWalletAutomatically = opensWalletAutomatically
        subscribeToEvents()
        if autoRestore { Task { await self.restore() } }
    }

    deinit { eventTask?.cancel() }

    /// Restores a stored session. Sets `.restoring`; the account arrives with the
    /// engine's `.connected` event; a failure sets `.disconnected`.
    public func restore() async {
        state = .restoring
        do {
            try await engine.restoreConnection()
        } catch {
            // The .connected event may arrive before restore finishes; do not
            // overwrite it.
            if !state.isConnected { state = .disconnected }
        }
    }

    /// Connects to one chosen wallet: opens it with a connect link and waits for
    /// the reply over the bridge. Throws if the wallet refuses, the attempt is
    /// cancelled or `timeout` passes; on success `state` becomes `.connected`
    /// and `account` is filled. A newer `connect` or `connectWithQR` call ends
    /// a pending one with `CancellationError` and leaves `state` and
    /// `connectLink` to the newer call.
    ///
    /// - Parameters:
    ///   - source: the wallet to open — its universal link and bridge URL.
    ///   - items: what to ask the wallet for; `.tonAddress` at the least.
    ///   - timeout: how long to wait for the wallet, counted from this call and
    ///     including the time the user spends in the wallet app. `nil`, the
    ///     default, waits as long as it takes. See ``sendTransaction(_:timeout:)``.
    public func connect(source: WalletConnectionSource, items: [ConnectItem],
                        timeout: Duration? = nil) async throws {
        connectAttempt += 1
        let attempt = connectAttempt
        connectLink = nil
        state = .connecting
        do {
            let event = try await Self.withTimeout(timeout) { [engine] in
                try await engine.connect(source: source, items: items)
            }
            // A superseded attempt leaves the newer attempt's state alone.
            guard attempt == connectAttempt else { return }
            state = Self.stateFromConnectEvent(event) ?? .disconnected
            connectedWalletName = Self.walletName(from: event) ?? connectedWalletName
            connectLink = nil
        } catch {
            if attempt == connectAttempt {
                state = .disconnected
                connectLink = nil
            }
            throw error
        }
    }
    
    /// "Second device" QR connect: the link is published to connectLink, no wallet
    /// is opened on this device. The reply arrives over the bridge.
    ///
    /// - Parameters:
    ///   - bridgeURLs: the bridges of every wallet the QR should reach; the first
    ///     one to answer wins.
    ///   - items: what to ask the wallet for; `.tonAddress` at the least.
    ///   - timeout: how long to keep the QR offer open. `nil`, the default,
    ///     waits as long as it takes. See ``sendTransaction(_:timeout:)``.
    public func connectWithQR(bridgeURLs: [String], items: [ConnectItem],
                              timeout: Duration? = nil) async throws {
        connectAttempt += 1
        let attempt = connectAttempt
        connectLink = nil
        state = .connecting
        do {
            let event = try await Self.withTimeout(timeout) { [engine] in
                try await engine.connectUniversal(bridgeURLs: bridgeURLs, items: items)
            }
            // A superseded attempt leaves the newer attempt's state alone.
            guard attempt == connectAttempt else { return }
            state = Self.stateFromConnectEvent(event) ?? .disconnected
            connectedWalletName = Self.walletName(from: event) ?? connectedWalletName
            connectLink = nil
        } catch {
            if attempt == connectAttempt {
                state = .disconnected
                connectLink = nil
            }
            throw error
        }
    }

    /// Asks the wallet to send a transaction, and waits for the user's answer.
    ///
    /// A refusal is not thrown: it comes back as `WalletResponse.error`, because
    /// "the user said no" is an outcome, not a failure. Throwing is reserved for
    /// the request never getting an answer at all. `operation` tracks the whole
    /// round trip for the UI.
    ///
    /// A retry repeats this payload verbatim, `validUntil` included. When the
    /// payload carries an expiry, take the closure overload below instead.
    ///
    /// - Parameters:
    ///   - payload: the transaction, sent as is; `from` is filled from the
    ///     connected account when left `nil`.
    ///   - timeout: how long to wait for the wallet's answer, counted from this
    ///     call. `nil`, the default, waits as long as it takes — a wallet request
    ///     has no natural deadline, and only cancelling the calling Task ends the
    ///     wait. With a deadline, the clock covers the whole round trip: reaching
    ///     the bridge, the user switching to the wallet, reading and approving the
    ///     request, and the reply coming back. So it is a budget for a person, not
    ///     for a network call — minutes, not seconds. When it passes, the request
    ///     is cancelled and ``TonConnectError/timeout(after:)`` is thrown;
    ///     `operation` shows a connection problem with a Retry, which repeats the
    ///     request under the same deadline.
    public func sendTransaction(_ payload: SendTransactionPayload,
                                timeout: Duration? = nil) async throws -> WalletResponse {
        try await sendTransaction(timeout: timeout) { payload }
    }

    /// Same request, but the payload is built at the moment of sending — including
    /// when ``retryLastOperation()`` sends it again.
    ///
    /// Use it whenever the payload is time-dependent (`validUntil`): a retry can
    /// run minutes later, and a stale `validUntil` makes the wallet reject the
    /// transaction.
    ///
    /// ```swift
    /// try await tonConnect.sendTransaction {
    ///     SendTransactionPayload(validUntil: Int(Date().timeIntervalSince1970) + 300,
    ///                            network: account.network, from: nil, messages: messages)
    /// }
    /// ```
    ///
    /// `timeout` is the same optional deadline as on ``sendTransaction(_:timeout:)``.
    public func sendTransaction(
        timeout: Duration? = nil,
        _ makePayload: @escaping @Sendable () -> SendTransactionPayload
    ) async throws -> WalletResponse {
        try await perform(.sendTransaction, timeout: timeout, isRetry: false) { engine in
            try await engine.sendTransaction(makePayload())
        }
    }

    /// Asks the wallet to sign text, raw bytes or a cell. Same contract as
    /// ``sendTransaction(_:timeout:)``: a refusal arrives as `WalletResponse.error`,
    /// and `timeout` is the same optional deadline.
    public func signData(_ payload: SignDataPayload,
                         timeout: Duration? = nil) async throws -> WalletResponse {
        try await signData(timeout: timeout) { payload }
    }

    /// Same request, but the payload is built at the moment of signing — including
    /// on a retry. See the closure overload of `sendTransaction` for why a
    /// captured payload can go stale between the first attempt and the second.
    public func signData(
        timeout: Duration? = nil,
        _ makePayload: @escaping @Sendable () -> SignDataPayload
    ) async throws -> WalletResponse {
        try await perform(.signData, timeout: timeout, isRetry: false) { engine in
            try await engine.signData(makePayload())
        }
    }

    /// One send or sign attempt — the body both requests share. Remembers itself
    /// as the last operation (a repeat is marked `isRetry`), drives `operation`
    /// through the round trip and publishes the outcome on `operationResults`
    /// once `operation` shows it.
    private func perform(
        _ kind: OperationKind,
        timeout: Duration?,
        isRetry: Bool,
        _ request: @escaping @Sendable (any TonConnectEngine) async throws -> WalletResponse
    ) async throws -> WalletResponse {
        operation = .pending(kind: kind)
        isOperationRequestSent = false
        lastOperation = { [weak self] in
            _ = try? await self?.perform(kind, timeout: timeout, isRetry: true, request)
        }
        do {
            let response = try await Self.withTimeout(timeout) { [engine] in
                try await request(engine)
            }
            if case .error(let code, let message, _) = response {
                operation = .failure(fromWalletResponseError: code, message: message)
            } else {
                operation = .success(kind: kind)
            }
            operationResultsSubject.send(OperationResult(kind: kind, result: .success(response), isRetry: isRetry))
            return response
        } catch {
            operation = .failure(from: error)
            operationResultsSubject.send(OperationResult(kind: kind, result: .failure(error), isRetry: isRetry))
            throw error
        }
    }

    /// Clears `operation` (for example when the user dismisses the result).
    public func clearOperation() { operation = nil }

    /// Repeats the last send/sign request. `operation` is not reset first; it
    /// goes straight to `.pending`.
    ///
    /// The repeat runs on its own, after the call it repeats has already returned
    /// or thrown, so its outcome cannot come back from that call. It is published
    /// on ``operationResults`` with `isRetry == true` — subscribe there to get the
    /// retry's ``WalletResponse``.
    ///
    /// - Warning: This sends a new request. After a lost connection or a timeout
    ///   the wallet may already have the first one and can still sign it, so a
    ///   user who approves both pays twice. A request that has been sent cannot
    ///   be recalled; check on-chain for the first payment where that matters.
    public func retryLastOperation() {
        let op = lastOperation
        connectLink = nil
        Task { await op?() }
    }
    
    /// Ends the session from the app's side: tells the wallet, drops the stored session
    /// and resets every observable property to the disconnected state.
    ///
    /// The reset happens even when the engine throws — a bridge that could not be
    /// reached loses the notice to the wallet, not the local teardown, and the
    /// facade must show what is true here: no session.
    public func disconnect() async throws {
        defer {
            state = .disconnected
            operation = nil // the operation ends with the session
            isOperationRequestSent = false
            lastOperation = nil // a retry without a session is meaningless
            connectLink = nil // the QR link is dead without a session too
            connectedWalletName = nil
        }
        try await engine.disconnect()
    }

    // MARK: - deadline

    /// Runs one wallet round trip under an optional deadline.
    ///
    /// `nil`: the call is awaited directly, and only cancelling the Task ends it.
    /// With a deadline the call races a timer in a task group; the loser is
    /// cancelled, so a timed-out request is torn down as after a cancel. A
    /// request the wallet already received may still be approved there.
    private static func withTimeout<T: Sendable>(
        _ timeout: Duration?,
        _ operation: @escaping @Sendable () async throws -> T
    ) async throws -> T {
        guard let timeout else { return try await operation() }
        return try await withThrowingTaskGroup(of: T.self) { group in
            group.addTask { try await operation() }
            group.addTask {
                try await Task.sleep(for: timeout)
                throw TonConnectError.timeout(after: timeout)
            }
            defer { group.cancelAll() } // the loser, whichever it is
            // Two children were added, so the first result cannot be nil.
            return try await group.next()!
        }
    }

    // MARK: - events (the single source of wallet-initiated events)
    private func subscribeToEvents() {
        eventTask = Task { [weak self] in
            guard let events = self?.engine.events else { return }
            for await event in events {
                self?.handle(event)
            }
        }
    }
    private func handle(_ event: TonConnectEvent) {
        switch event {
        case .connected(let connectEvent):
            state = Self.stateFromConnectEvent(connectEvent) ?? state
            connectedWalletName = Self.walletName(from: connectEvent) ?? connectedWalletName
        case .disconnected:
            state = .disconnected // wallet-initiated — no method call involved
            operation = nil
            isOperationRequestSent = false
            lastOperation = nil
            connectLink = nil
            connectedWalletName = nil
        case .transactionResponse:
            break
        case .connectLinkGenerated(let url):
            connectLink = url
        case .requestSent:
            isOperationRequestSent = true
        }
    }

    /// ConnectEvent.success with ton_addr → .connected(Account); connect_error → nil.
    static func stateFromConnectEvent(_ event: ConnectEvent) -> ConnectionState? {
        guard case .success(_, let payload, _) = event else { return nil }
        for item in payload.items {
            if case .tonAddress(let reply) = item {
                return .connected(Account(
                    address: reply.address, network: reply.network,
                    publicKey: reply.publicKey, walletStateInit: reply.walletStateInit))
            }
        }
        return nil
    }
    
    /// Wallet name from ConnectEvent.success (spec: DeviceInfo.appName).
    /// An empty name (sparse DeviceInfo) yields nil so the UI keeps its fallback.
    static func walletName(from event: ConnectEvent) -> String? {
        guard case .success(_, let payload, _) = event else { return nil }
        return payload.device.appName.isEmpty ? nil : payload.device.appName
    }
}
