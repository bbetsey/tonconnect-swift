import Foundation

/// The observable connection state.
///
/// ## Restored session or fresh connection
///
/// There is no separate flag for "this session came from storage": the state
/// right before `.connected` already says it. A restore goes
/// `.restoring` → `.connected`, a connection the user has just approved goes
/// `.connecting` → `.connected`. Watch the previous value when you need to
/// tell them apart, for example to greet the user only after a fresh connect.
///
/// Test for `.connecting` rather than for "not `.restoring`": if the engine
/// reports a stored session after ``TonConnect/restore()`` has already failed,
/// the state goes `.disconnected` → `.connected`.
public enum ConnectionState: Equatable, Sendable {
    case disconnected
    case restoring
    case connecting
    case connected(Account)

    /// Whether a wallet is connected.
    public var isConnected: Bool {
        if case .connected = self { return true }
        return false
    }
    /// The connected account, or `nil` when no wallet is connected.
    public var account: Account? {
        if case .connected(let account) = self { return account }
        return nil
    }
}
