import Foundation

/// The observable connection state. One enum — not a set of booleans, so
/// "connecting and connected at once" is inexpressible. The @tonconnect/ui
/// pattern: the facade passes through .restoring at startup.
///
/// ## Restored session or fresh connection
///
/// There is no separate flag for "this session came from storage": the state
/// right before `.connected` already says it. A restore goes
/// `.restoring` → `.connected`, a connection the user has just approved goes
/// `.connecting` → `.connected`. Watch the previous value when you need to
/// tell them apart, for example to greet the user only after a fresh connect.
///
/// Test for `.connecting` rather than for "not `.restoring`": when an engine
/// reports a stored session only after ``TonConnect/restore()`` has given up
/// waiting, the state passes through `.disconnected` on its way to `.connected`.
public enum ConnectionState: Equatable, Sendable {
    case disconnected
    case restoring
    case connecting
    case connected(Account)

    /// Computed shortcuts (permissible on top of the enum).
    public var isConnected: Bool {
        if case .connected = self { return true }
        return false
    }
    public var account: Account? {
        if case .connected(let account) = self { return account }
        return nil
    }
}
