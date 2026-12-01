import Foundation
import Testing
import TonConnectUI

/// Builds registry entries through the public decoder (the memberwise
/// initializer is internal). `rank` and `ui` are raw JSON fragments, so a test
/// can hand the decoder any malformed value.
enum RankFixtures {
    static func json(appName: String, name: String? = nil, rank: String? = nil, ui: String? = nil) -> String {
        var fields = [
            #""app_name": "\#(appName)""#,
            #""name": "\#(name ?? appName)""#,
            #""image": "https://example.com/\#(appName).png""#,
            #""universal_url": "https://example.com/\#(appName)/tc""#,
            #""bridge": [ { "type": "sse", "url": "https://bridge.example.com/\#(appName)" } ]"#,
            #""platforms": ["ios"]"#,
        ]
        if let rank { fields.append(#""rank": \#(rank)"#) }
        if let ui { fields.append(#""ui": \#(ui)"#) }
        return "{ " + fields.joined(separator: ", ") + " }"
    }

    static func decode(_ objects: [String]) throws -> [WalletsListEntry] {
        try WalletsListEntry.decodeList(from: Data("[\(objects.joined(separator: ","))]".utf8))
    }

    /// One entry per (app name, rank); `nil` leaves the key out.
    static func wallets(_ specs: [(String, Int?)]) throws -> [WalletsListEntry] {
        try decode(specs.map { json(appName: $0.0, rank: $0.1.map(String.init)) })
    }

    static func entry(name: String) throws -> WalletsListEntry {
        try #require(try decode([json(appName: "named", name: name)]).first)
    }
}

/// SplitMix64: a tiny seeded generator so shuffle tests repeat exactly.
struct SeededGenerator: RandomNumberGenerator {
    private var state: UInt64
    init(seed: UInt64) { state = seed }
    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}

struct WalletsListRankDecodingTests {

    // MARK: - rank

    @Test func testDecodeListKeepsPositiveIntegerRank() throws {
        let entries = try RankFixtures.decode([RankFixtures.json(appName: "ranked", rank: "3")])
        #expect(entries.count == 1)
        #expect(entries.first?.rank == 3)
    }

    @Test func testDecodeListReadsIntegralFloatRankAsInteger() throws {
        let entries = try RankFixtures.decode([RankFixtures.json(appName: "ranked", rank: "2.0")])
        #expect(entries.count == 1)
        #expect(entries.first?.rank == 2)
    }

    @Test func testDecodeListWithoutRankKeyGivesNilRank() throws {
        let entries = try RankFixtures.decode([RankFixtures.json(appName: "plain")])
        #expect(entries.count == 1)
        #expect(entries.first?.rank == nil)
    }

    @Test(arguments: ["0", "-1", "1.5", "\"1\"", "null", "true", "[1]", "{ \"value\": 1 }"])
    func testDecodeListKeepsEntryWithInvalidRankAsNil(rank: String) throws {
        let entries = try RankFixtures.decode([
            RankFixtures.json(appName: "invalid", rank: rank),
            RankFixtures.json(appName: "neighbour", rank: "1"),
        ])
        #expect(entries.map(\.appName) == ["invalid", "neighbour"])
        #expect(entries.first?.rank == nil)
        #expect(entries.last?.rank == 1)
    }

    // MARK: - ui

    @Test(arguments: ["\"transparent\"", "true", "42", "[]", "{ \"isButtonTransparent\": \"yes\" }"])
    func testDecodeListKeepsEntryWithAnyUIValue(ui: String) throws {
        let entries = try RankFixtures.decode([RankFixtures.json(appName: "styled", ui: ui)])
        #expect(entries.count == 1)
        #expect(entries.first?.appName == "styled")
    }

    @Test func testDecodeListStillSkipsEntryWithoutUniversalURLWhenRankIsValid() throws {
        let broken = """
        { "app_name": "broken", "name": "Broken", "image": "https://example.com/b.png",
          "bridge": [ { "type": "sse", "url": "https://bridge.example.com" } ],
          "platforms": ["ios"], "rank": 1 }
        """
        let entries = try RankFixtures.decode([broken, RankFixtures.json(appName: "good")])
        #expect(entries.map(\.appName) == ["good"])
    }
}

struct WalletsListRankOrderingTests {

    private func names(_ wallets: [WalletsListEntry]) -> [String] { wallets.map(\.appName) }

    // MARK: - orderedByRank

    @Test func testOrderedByRankWithoutRanksKeepsIncomingOrder() throws {
        let wallets = try RankFixtures.wallets([("a", nil), ("b", nil), ("c", nil)])
        #expect(names(WalletsListEntry.orderedByRank(wallets)) == ["a", "b", "c"])
    }

    @Test func testOrderedByRankMovesSingleRankedWalletToItsPlace() throws {
        let wallets = try RankFixtures.wallets([("a", nil), ("b", nil), ("c", 1), ("d", nil)])
        #expect(names(WalletsListEntry.orderedByRank(wallets)) == ["c", "a", "b", "d"])
    }

    @Test func testOrderedByRankFillsFreePlacesWithUnrankedWalletsInOrder() throws {
        let wallets = try RankFixtures.wallets([("a", nil), ("b", 3), ("c", nil), ("d", 1), ("e", nil)])
        #expect(names(WalletsListEntry.orderedByRank(wallets)) == ["d", "a", "b", "c", "e"])
    }

    @Test func testOrderedByRankKeepsIncomingOrderAmongEqualRanks() throws {
        let wallets = try RankFixtures.wallets([("a", 2), ("b", nil), ("c", 2), ("d", nil)])
        #expect(names(WalletsListEntry.orderedByRank(wallets)) == ["b", "a", "c", "d"])
    }

    @Test func testOrderedByRankGivesTakenPlaceToNextFreeOne() throws {
        let wallets = try RankFixtures.wallets([("a", 2), ("b", 1), ("c", 2)])
        #expect(names(WalletsListEntry.orderedByRank(wallets)) == ["b", "a", "c"])
    }

    @Test func testOrderedByRankPutsRankBeyondListLengthLast() throws {
        let wallets = try RankFixtures.wallets([("a", 10), ("b", nil), ("c", nil)])
        #expect(names(WalletsListEntry.orderedByRank(wallets)) == ["b", "c", "a"])
    }

    // MARK: - shufflingRankTies

    @Test func testShufflingRankTiesMovesOnlyTiedWalletsAndKeepsThemAll() throws {
        let wallets = try RankFixtures.wallets(
            [("a", 1), ("b", 2), ("c", nil), ("d", 2), ("e", 2), ("f", 5), ("g", 5)]
        )
        var sawReorder = false
        for seed in UInt64(0)..<32 {
            var generator = SeededGenerator(seed: seed)
            let shuffled = names(WalletsListEntry.shufflingRankTies(wallets, using: &generator))
            #expect(shuffled[0] == "a")
            #expect(shuffled[2] == "c")
            #expect(Set([1, 3, 4].map { shuffled[$0] }) == ["b", "d", "e"])
            #expect(Set([5, 6].map { shuffled[$0] }) == ["f", "g"])
            if shuffled != names(wallets) { sawReorder = true }
        }
        #expect(sawReorder, "32 seeds never reordered a tie")
    }

    @Test func testShufflingRankTiesWithSameSeedRepeatsResult() throws {
        let wallets = try RankFixtures.wallets([("a", 3), ("b", 3), ("c", 3), ("d", 3)])
        var first = SeededGenerator(seed: 7)
        var second = SeededGenerator(seed: 7)
        #expect(names(WalletsListEntry.shufflingRankTies(wallets, using: &first))
            == names(WalletsListEntry.shufflingRankTies(wallets, using: &second)))
    }

    @Test func testShufflingRankTiesWithoutTiesKeepsOrder() throws {
        let wallets = try RankFixtures.wallets([("a", 2), ("b", nil), ("c", 1), ("d", nil)])
        var generator = SeededGenerator(seed: 1)
        #expect(names(WalletsListEntry.shufflingRankTies(wallets, using: &generator)) == ["a", "b", "c", "d"])
        #expect(names(WalletsListEntry.shufflingRankTies(wallets)) == ["a", "b", "c", "d"])
    }
}

struct WalletsListDisplayNameTests {

    @Test func testDisplayNameStripsTrailingNote() throws {
        #expect(try RankFixtures.entry(name: "Walt (ex. Wallet)").displayName == "Walt")
    }

    @Test func testDisplayNameStripsNoteWithoutSpaceBeforeIt() throws {
        #expect(try RankFixtures.entry(name: "Walt(note)").displayName == "Walt")
    }

    @Test func testDisplayNameWithoutNoteReturnsName() throws {
        #expect(try RankFixtures.entry(name: "Tonkeeper").displayName == "Tonkeeper")
    }

    @Test func testDisplayNameLeavesNestedParenthesesUntouched() throws {
        #expect(try RankFixtures.entry(name: "A (b (c))").displayName == "A (b (c))")
    }

    @Test func testDisplayNameLeavesMiddleParenthesesUntouched() throws {
        #expect(try RankFixtures.entry(name: "Foo (bar) Baz").displayName == "Foo (bar) Baz")
    }

    @Test func testDisplayNameStripsOnlyLastOfTwoNotes() throws {
        #expect(try RankFixtures.entry(name: "A (b) (c)").displayName == "A (b)")
    }

    @Test func testDisplayNameOfNameThatIsOnlyNoteReturnsName() throws {
        #expect(try RankFixtures.entry(name: "(ex. Wallet)").displayName == "(ex. Wallet)")
    }
}
