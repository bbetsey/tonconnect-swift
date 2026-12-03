import Foundation

/// Session-scoped storage key scheme: "session.<sessionId>.<field>".
/// Only the default session is used; the session id in the key allows several
/// without a storage-format change.
public enum SessionKey {
    public static let defaultSessionId = "default"

    public static func make(sessionId: String, field: String) -> String {
        "session.\(sessionId).\(field)"
    }
}
