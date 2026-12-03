import Foundation
import Security

/// The default session store: `TonConnectStorage` on top of the Keychain, so
/// the session survives app restarts.
///
/// The Keychain is unavailable to a package's test bundle without a host app
/// (`errSecMissingEntitlement`).
public struct KeychainStorage: TonConnectStorage {
    private let service: String

    /// - Parameter service: the Keychain service the session is filed under.
    ///   Override it to keep two dApps inside one app from sharing a session.
    ///
    /// On macOS the initializer is marked deprecated to warn that the platform
    /// is not supported; `unavailable` would break the macOS test build.
    #if os(macOS)
    @available(macOS, deprecated: 14, message: """
        macOS is not a supported platform. This writes to the legacy file-based \
        keychain, where kSecAttrAccessibleAfterFirstUnlock has no effect; the \
        package builds on macOS only so swift build, swift test and DocC have a host.
        """)
    #endif
    public init(service: String = "tonconnect-swift") {
        self.service = service
    }

    public func set(_ value: String, forKey key: String) async throws {
        let data = Data(value.utf8)
        var query = baseQuery(forKey: key)
        query[kSecValueData as String] = data
        // Readable after first unlock (not the device-only variant). The
        // iCloud-sync attribute is never set (defaults to false), so session
        // material stays on this device. A biometric access-control attribute
        // cannot be added here: combined with an accessibility flag it fails
        // with errSecParam (-50).
        query[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock

        let status = SecItemAdd(query as CFDictionary, nil)
        if status == errSecDuplicateItem {
            let attributesToUpdate: [String: Any] = [kSecValueData as String: data]
            let updateStatus = SecItemUpdate(
                baseQuery(forKey: key) as CFDictionary,
                attributesToUpdate as CFDictionary
            )
            guard updateStatus == errSecSuccess else {
                throw TonConnectError.storageFailure(status: updateStatus)
            }
        } else if status != errSecSuccess {
            throw TonConnectError.storageFailure(status: status)
        }
    }

    public func get(_ key: String) async throws -> String? {
        var query = baseQuery(forKey: key)
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne

        var result: AnyObject?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        if status == errSecItemNotFound { return nil }
        guard status == errSecSuccess, let data = result as? Data else {
            throw TonConnectError.storageFailure(status: status)
        }
        return String(data: data, encoding: .utf8)
    }

    public func remove(_ key: String) async throws {
        let status = SecItemDelete(baseQuery(forKey: key) as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else {
            throw TonConnectError.storageFailure(status: status)
        }
    }

    private func baseQuery(forKey key: String) -> [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: key,
        ]
    }
}
