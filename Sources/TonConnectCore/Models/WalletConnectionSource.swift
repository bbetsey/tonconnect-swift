import Foundation

/// The connection source for a specific wallet: the same shape as
/// @tonconnect/sdk's WalletConnectionSourceHTTP {universalLink, bridgeUrl},
/// filled from a registry entry's `universal_url` and SSE `bridge[].url`.
public struct WalletConnectionSource: Codable, Equatable, Sendable {
    public let universalLink: String
    public let bridgeUrl: String

    public init(universalLink: String, bridgeUrl: String) {
        self.universalLink = universalLink
        self.bridgeUrl = bridgeUrl
    }
}
