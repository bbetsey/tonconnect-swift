import Foundation
import TonConnectCore // Feature, WalletConnectionSource

/// An entry of the official wallets-v2.json wallet registry.
/// Schema verified 2026-07-15 by fetching the file directly: the field is named
/// simply image, no _url suffix.
public struct WalletsListEntry: Codable, Equatable, Sendable, Identifiable {
    public var id: String { appName }
    public let appName: String
    public let name: String
    public let image: URL // the key is "image", not a _url-suffixed variant
    public let aboutURL: URL?
    public let universalURL: URL
    public let deepLink: String?
    public let bridge: [BridgeEntry]
    public let platforms: [String]
    public let features: [Feature]? // Core's Feature reused (the shape matches)
    /// Presentation hints the registry attaches to a wallet (the `ui` object,
    /// added 2026-10). They say how a wallet is drawn, never how it is reached;
    /// absent for most wallets, so every field inside is optional too. A
    /// malformed `ui` value decodes as `nil`, the entry stays.
    public let ui: UIHints?
    /// The 1-based place the registry asks for this wallet in the picker
    /// (SDK parity: `rank` as `wallets-list-manager.ts` reads it). Only a positive integer is kept;
    /// zero, a negative or fractional number, a string, `null` or an absent key
    /// all decode as `nil` without dropping the entry. Apply it with
    /// ``orderedByRank(_:)``.
    public let rank: Int?

    private enum CodingKeys: String, CodingKey {
        case appName = "app_name"
        case name, image
        case aboutURL = "about_url"
        case universalURL = "universal_url"
        case deepLink, bridge, platforms, features, ui, rank
    }

    /// One bridge a wallet offers. A wallet may list several: an `sse` entry
    /// carries a `url` we can talk to, a `js` entry only a browser-extension key.
    public struct BridgeEntry: Codable, Equatable, Sendable {
        public let type: String // "sse" | "js"
        public let url: String? // "sse" only
        public let key: String? // "js" only
    }

    /// The registry's `ui` object (SDK parity: `WalletInfoUI`). Lets the
    /// registry restyle a promoted wallet without a package release.
    public struct UIHints: Codable, Equatable, Sendable {
        /// Draw this wallet's promoted button without a background fill.
        public let isButtonTransparent: Bool?
    }
}

extension WalletsListEntry {
    /// Bridge is an array of heterogeneous entries; we need an sse one with a non-empty url.
    public var sseBridge: BridgeEntry? { bridge.first { $0.type == "sse" && $0.url != nil } }

    /// Applicable on iOS = declares the ios platform AND has an sse bridge.
    public var isApplicableOnIOS: Bool { platforms.contains("ios") && sseBridge != nil }

    /// The connect() pairing — no repackaging, straight to the Core type.
    public func makeConnectionSource() -> WalletConnectionSource? {
        guard let bridgeURL = sseBridge?.url else { return nil }
        return WalletConnectionSource(universalLink: universalURL.absoluteString, bridgeUrl: bridgeURL)
    }

    /// The SSE bridges of the given wallets, each once, in first-seen order —
    /// the list a "second device" QR connect subscribes to. Several wallets share
    /// a bridge (the 2026-11-28 registry has 32 iOS-applicable wallets on 25 bridges), and the engine keeps
    /// one subscription per bridge, so duplicates would only double the traffic.
    /// A wallet without an SSE bridge contributes nothing.
    public static func sseBridgeURLs(of wallets: [WalletsListEntry]) -> [String] {
        var seen = Set<String>()
        return wallets.compactMap { $0.sseBridge?.url }.filter { seen.insert($0).inserted }
    }
}

extension WalletsListEntry {
    /// Lenient list decoding: a broken entry is skipped instead of failing the
    /// whole array. The real wallets-v2.json contains browser-extension entries
    /// WITHOUT a universal_url (6 in the 2026-11-28 snapshot) — a strict
    /// decode([WalletsListEntry].self) would fail entirely.
    public static func decodeList(from data: Data) throws -> [WalletsListEntry] {
        try JSONDecoder().decode([FailableEntry].self, from: data).compactMap(\.entry)
    }

    private struct FailableEntry: Decodable {
        let entry: WalletsListEntry?
        init(from decoder: Decoder) throws { entry = try? WalletsListEntry(from: decoder) }
    }
}

extension WalletsListEntry {
    /// Decodes an entry the way the registry is read upstream
    /// (`wallets-list-manager.ts`): the required fields fail as before (a missing
    /// `universal_url` still drops the entry from ``decodeList(from:)``), while a
    /// `rank` or `ui` the picker cannot use only becomes `nil`.
    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        appName = try container.decode(String.self, forKey: .appName)
        name = try container.decode(String.self, forKey: .name)
        image = try container.decode(URL.self, forKey: .image)
        aboutURL = try container.decodeIfPresent(URL.self, forKey: .aboutURL)
        universalURL = try container.decode(URL.self, forKey: .universalURL)
        deepLink = try container.decodeIfPresent(String.self, forKey: .deepLink)
        bridge = try container.decode([BridgeEntry].self, forKey: .bridge)
        platforms = try container.decode([String].self, forKey: .platforms)
        features = try container.decodeIfPresent([Feature].self, forKey: .features)
        ui = (try? container.decodeIfPresent(UIHints.self, forKey: .ui)) ?? nil
        rank = Self.decodeRank(from: container)
    }

    /// A positive integer, as upstream's `Number.isInteger(rank) && rank >= 1`;
    /// `2.0` counts as the integer 2, as it does in JavaScript.
    private static func decodeRank(from container: KeyedDecodingContainer<CodingKeys>) -> Int? {
        if let value = (try? container.decodeIfPresent(Int.self, forKey: .rank)) ?? nil {
            return value >= 1 ? value : nil
        }
        guard let number = (try? container.decodeIfPresent(Double.self, forKey: .rank)) ?? nil,
              let value = Int(exactly: number), value >= 1 else { return nil }
        return value
    }
}

extension WalletsListEntry {
    /// Orders wallets by their registry ``rank``, the 1-based place each asks
    /// for in the list (SDK parity: `orderWalletsByRank` in
    /// `packages/ui/src/app/utils/wallets.ts`, without the pinned prefix this
    /// package has no use for). A wallet whose place is taken gets the next free
    /// one, so wallets sharing a rank follow each other in their incoming order,
    /// and wallets without a rank fill the free places in theirs. A rank beyond
    /// the list's length puts the wallet after every unranked one. Without
    /// ranks, the order is returned unchanged.
    public static func orderedByRank(_ wallets: [WalletsListEntry]) -> [WalletsListEntry] {
        // Sorted by (rank, incoming index): stable regardless of the sort algorithm.
        let ranked = wallets.enumerated()
            .compactMap { item in item.element.rank.map { (rank: $0, index: item.offset, wallet: item.element) } }
            .sorted { ($0.rank, $0.index) < ($1.rank, $1.index) }
        guard !ranked.isEmpty else { return wallets }
        let unranked = wallets.filter { $0.rank == nil }

        var ordered: [WalletsListEntry] = []
        ordered.reserveCapacity(wallets.count)
        var nextRanked = 0
        var nextUnranked = 0
        while ordered.count < wallets.count {
            let isRankedWalletDue = nextRanked < ranked.count
                && (ranked[nextRanked].rank <= ordered.count + 1 || nextUnranked == unranked.count)
            if isRankedWalletDue {
                ordered.append(ranked[nextRanked].wallet)
                nextRanked += 1
            } else {
                ordered.append(unranked[nextUnranked])
                nextUnranked += 1
            }
        }
        return ordered
    }

    /// Puts the wallets that share a ``rank`` in a random order among the places
    /// they hold, leaving every other wallet where it is (SDK parity:
    /// `shuffleRankTies`). Each group of ties is shuffled fairly
    /// (Fisher–Yates), groups in the order their rank first appears.
    /// - Parameters:
    ///   - wallets: The list to shuffle, usually before ``orderedByRank(_:)``.
    ///   - generator: The source of randomness; pass a seeded one for a
    ///     repeatable result.
    public static func shufflingRankTies(_ wallets: [WalletsListEntry],
                                         using generator: inout some RandomNumberGenerator) -> [WalletsListEntry] {
        var ranks: [Int] = [] // first-appearance order, like the upstream Map
        var placesByRank: [Int: [Int]] = [:]
        for (place, wallet) in wallets.enumerated() {
            guard let rank = wallet.rank else { continue }
            if placesByRank[rank] == nil { ranks.append(rank) }
            placesByRank[rank, default: []].append(place)
        }

        var shuffled = wallets
        for rank in ranks {
            let places = placesByRank[rank] ?? []
            for i in stride(from: places.count - 1, to: 0, by: -1) {
                let j = Int.random(in: 0...i, using: &generator)
                shuffled.swapAt(places[i], places[j])
            }
        }
        return shuffled
    }

    /// ``shufflingRankTies(_:using:)`` with the system's random number generator.
    public static func shufflingRankTies(_ wallets: [WalletsListEntry]) -> [WalletsListEntry] {
        var generator = SystemRandomNumberGenerator()
        return shufflingRankTies(wallets, using: &generator)
    }

    /// ``name`` without a trailing parenthesised note, for a tile that fits one
    /// line (SDK parity: `stripWalletNameNote`): "Walt (ex. Wallet)" becomes
    /// "Walt". A name with no such note, or one that is only a note, is
    /// returned unchanged.
    public var displayName: String {
        guard let match = name.wholeMatch(of: #/(.+?)\s*\([^()]+\)/#) else { return name }
        return String(match.output.1)
    }
}

extension WalletsListEntry: Hashable {
    public func hash(into hasher: inout Hasher) {
        hasher.combine(appName)
    }
}

extension WalletsListEntry {
    /// The link that brings an ALREADY connected wallet to the front so the user
    /// can confirm a pending request (SDK parity: url-strategy-helpers.ts,
    /// redirectToTelegram / redirectToWallet). There is no connect payload here —
    /// only the return strategy — but a Telegram wallet still needs the Mini App
    /// transport: a direct `/start` link plus `startapp`. A plain `ret=` query is
    /// dropped by Telegram and the wallet opens on its default screen instead of
    /// the request (the same root cause as bug 8 on connect).
    public func wakeLink(returnStrategy: ReturnStrategy) -> URL {
        var link = universalURL
        if WalletLink.isTelegram(link),
           var components = URLComponents(url: link, resolvingAgainstBaseURL: false) {
            WalletLink.convertToDirectLink(&components)
            link = components.url ?? link
        }
        return WalletLink.appendingReturnStrategy(returnStrategy.queryValue, to: link)
    }

    /// Finds the registry entry for the name the wallet reported in its
    /// `DeviceInfo.appName`. The two sides spell the same wallet differently —
    /// the registry has `app_name: "telegram-wallet"` and `name: "Walt (ex. Wallet)"`,
    /// and a wallet may answer "Telegram Wallet" — so the comparison drops case and
    /// every separator instead of demanding equality. No match means no wake link,
    /// and the user is left tapping into the wallet by hand.
    public static func matching(walletName: String,
                                in wallets: [WalletsListEntry]) -> WalletsListEntry? {
        let needle = normalizedName(walletName)
        guard !needle.isEmpty else { return nil }
        return wallets.first {
            normalizedName($0.appName) == needle || normalizedName($0.name) == needle
        }
    }

    private static func normalizedName(_ value: String) -> String {
        value.lowercased().filter { $0.isLetter || $0.isNumber }
    }
}
