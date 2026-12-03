import Foundation

/// String key-value storage abstraction for TON Connect session material.
/// The same three operations as the JS SDK's IStorage, so the JSCore engine
/// bridges it directly.
public protocol TonConnectStorage: Sendable {
    func get(_ key: String) async throws -> String?
    func set(_ value: String, forKey key: String) async throws
    func remove(_ key: String) async throws
}
