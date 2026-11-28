import Foundation
import Testing
@testable import TonConnectUI

struct WalletPickerHomeLayoutTests {

    private func names(_ wallets: [WalletsListEntry]) -> [String] { wallets.map(\.appName) }

    /// `count` ordinary wallets named w1, w2, … without a rank.
    private func plain(_ count: Int) -> [(String, Int?)] {
        (1...count).map { ("w\($0)", nil) }
    }

    // MARK: - primary button

    @Test func testPrimaryWalletIsTelegramNotWalt() throws {
        let wallets = try RankFixtures.wallets([("telegram-wallet", nil), ("telegram", nil), ("tonkeeper", nil)])
        let layout = WalletPickerHomeLayout(wallets: wallets, showsSecondaryButton: false)
        #expect(layout.primaryWallet?.appName == "telegram")
        #expect(layout.title == "Use your Telegram wallet")
        #expect(layout.rowLabel == "Or choose another app:")
    }

    @Test func testWaltStaysInRowNextToTelegramButton() throws {
        let wallets = try RankFixtures.wallets([("telegram", nil), ("telegram-wallet", nil), ("tonkeeper", nil)])
        let layout = WalletPickerHomeLayout(wallets: wallets, showsSecondaryButton: false)
        #expect(names(layout.rowWallets) == ["telegram-wallet", "tonkeeper"])
    }

    @Test func testWithoutTelegramThereIsNoPrimaryWalletAndTitleAsksForTONWallet() throws {
        let wallets = try RankFixtures.wallets([("telegram-wallet", nil), ("tonkeeper", nil)])
        let layout = WalletPickerHomeLayout(wallets: wallets, showsSecondaryButton: false)
        #expect(layout.primaryWallet == nil)
        #expect(layout.title == "Connect your TON wallet")
        #expect(layout.rowLabel == "Choose an app:")
        #expect(names(layout.rowWallets) == ["telegram-wallet", "tonkeeper"])
    }

    // MARK: - Gram Wallet button

    @Test func testGramWalletIsRowTileWhenSecondaryButtonIsOff() throws {
        let wallets = try RankFixtures.wallets([("telegram", nil), ("gramwallet", nil), ("tonkeeper", nil)])
        let layout = WalletPickerHomeLayout(wallets: wallets, showsSecondaryButton: false)
        #expect(layout.secondaryWallet == nil)
        #expect(names(layout.rowWallets) == ["gramwallet", "tonkeeper"])
    }

    @Test func testGramWalletLeavesRowForButtonWhenSecondaryButtonIsOn() throws {
        let wallets = try RankFixtures.wallets([("telegram", nil), ("gramwallet", nil), ("tonkeeper", nil)])
        let layout = WalletPickerHomeLayout(wallets: wallets, showsSecondaryButton: true)
        #expect(layout.secondaryWallet?.appName == "gramwallet")
        #expect(names(layout.rowWallets) == ["tonkeeper"])
    }

    @Test func testGramWalletButtonAloneGivesOtherAppLabel() throws {
        let wallets = try RankFixtures.wallets([("gramwallet", nil), ("tonkeeper", nil)])
        let layout = WalletPickerHomeLayout(wallets: wallets, showsSecondaryButton: true)
        #expect(layout.primaryWallet == nil)
        #expect(layout.title == "Connect your TON wallet")
        #expect(layout.rowLabel == "Or choose another app:")
    }

    // MARK: - row and View all tile

    @Test func testSevenCandidatesAllShowWithoutViewAllTile() throws {
        let wallets = try RankFixtures.wallets([("telegram", nil)] + plain(7))
        let layout = WalletPickerHomeLayout(wallets: wallets, showsSecondaryButton: false)
        #expect(!layout.showsViewAllTile)
        #expect(names(layout.rowWallets) == ["w1", "w2", "w3", "w4", "w5", "w6", "w7"])
        #expect(layout.collageWallets.isEmpty)
    }

    @Test func testEightCandidatesShowFirstThreeAndViewAllTile() throws {
        let wallets = try RankFixtures.wallets([("telegram", nil)] + plain(8))
        let layout = WalletPickerHomeLayout(wallets: wallets, showsSecondaryButton: false)
        #expect(layout.showsViewAllTile)
        #expect(names(layout.rowWallets) == ["w1", "w2", "w3"])
    }

    @Test func testPromotedWalletsDoNotCountAsCandidates() throws {
        let wallets = try RankFixtures.wallets([("telegram", nil), ("gramwallet", nil)] + plain(7))
        #expect(WalletPickerHomeLayout(wallets: wallets, showsSecondaryButton: true).showsViewAllTile == false)
        #expect(WalletPickerHomeLayout(wallets: wallets, showsSecondaryButton: false).showsViewAllTile == true)
    }

    @Test func testCollageShowsFourCandidatesAfterVisibleThree() throws {
        let wallets = try RankFixtures.wallets(plain(10))
        let layout = WalletPickerHomeLayout(wallets: wallets, showsSecondaryButton: false)
        #expect(names(layout.collageWallets) == ["w4", "w5", "w6", "w7"])
    }

    // MARK: - compact mode

    @Test func testCompactRowIsNotFoldableWithoutButtonAboveRow() throws {
        let wallets = try RankFixtures.wallets([("tonkeeper", nil), ("w1", nil)])
        let layout = WalletPickerHomeLayout(wallets: wallets, showsSecondaryButton: true, isCompact: true)
        #expect(!layout.isRowFoldable)
        #expect(layout.showsRowLabel)
        #expect(layout.toggleWallets.isEmpty)
    }

    @Test func testCompactRowIsFoldableUnderTelegramButton() throws {
        let wallets = try RankFixtures.wallets([("telegram", nil), ("tonkeeper", nil)])
        let layout = WalletPickerHomeLayout(wallets: wallets, showsSecondaryButton: false, isCompact: true)
        #expect(layout.isRowFoldable)
        #expect(!layout.showsRowLabel)
    }

    @Test func testCompactRowIsFoldableUnderGramWalletButtonAlone() throws {
        let wallets = try RankFixtures.wallets([("gramwallet", nil), ("tonkeeper", nil)])
        let layout = WalletPickerHomeLayout(wallets: wallets, showsSecondaryButton: true, isCompact: true)
        #expect(layout.isRowFoldable)
    }

    @Test func testCompactRowIsNotFoldableWhenRowIsEmpty() throws {
        let wallets = try RankFixtures.wallets([("telegram", nil), ("gramwallet", nil)])
        let layout = WalletPickerHomeLayout(wallets: wallets, showsSecondaryButton: true, isCompact: true)
        #expect(layout.rowWallets.isEmpty)
        #expect(!layout.isRowFoldable)
        #expect(layout.toggleWallets.isEmpty)
    }

    @Test func testRowIsNotFoldableWhenCompactIsOff() throws {
        let wallets = try RankFixtures.wallets([("telegram", nil), ("tonkeeper", nil)])
        let layout = WalletPickerHomeLayout(wallets: wallets, showsSecondaryButton: false, isCompact: false)
        #expect(!layout.isRowFoldable)
        #expect(layout.showsRowLabel)
        #expect(layout.toggleWallets.isEmpty)
    }

    @Test func testToggleShowsFirstThreeRowWallets() throws {
        let wallets = try RankFixtures.wallets([("telegram", nil)] + plain(5))
        let layout = WalletPickerHomeLayout(wallets: wallets, showsSecondaryButton: false, isCompact: true)
        #expect(names(layout.toggleWallets) == ["w1", "w2", "w3"])
    }

    @Test func testToggleShowsEveryRowWalletWhenRowHasFewerThanThree() throws {
        let wallets = try RankFixtures.wallets([("telegram", nil)] + plain(2))
        let layout = WalletPickerHomeLayout(wallets: wallets, showsSecondaryButton: false, isCompact: true)
        #expect(names(layout.toggleWallets) == ["w1", "w2"])
    }

    @Test func testToggleThumbnailsFollowRankOrderAndSkipPromotedWallets() throws {
        let wallets = try RankFixtures.wallets(
            [("telegram", 1), ("gramwallet", 1), ("w1", nil), ("w2", 2), ("w3", nil), ("w4", 1)]
        )
        let layout = WalletPickerHomeLayout(wallets: wallets, showsSecondaryButton: true, isCompact: true)
        #expect(names(layout.toggleWallets) == ["w4", "w2", "w1"])
    }

    // MARK: - rank order

    @Test func testRowAndCollageFollowRankOrder() throws {
        let wallets = try RankFixtures.wallets(
            [("telegram", 1), ("w1", nil), ("w2", nil), ("w3", 1), ("w4", nil),
             ("w5", nil), ("w6", 2), ("w7", nil), ("w8", nil)]
        )
        let layout = WalletPickerHomeLayout(wallets: wallets, showsSecondaryButton: false)
        #expect(names(layout.rowWallets) == ["w3", "w6", "w1"])
        #expect(names(layout.collageWallets) == ["w2", "w4", "w5", "w7"])
    }

    @Test func testGridListsEveryWalletInRankOrderIncludingPromoted() throws {
        let wallets = try RankFixtures.wallets(
            [("w1", nil), ("gramwallet", nil), ("telegram", 1), ("w2", 2)]
        )
        let layout = WalletPickerHomeLayout(wallets: wallets, showsSecondaryButton: true)
        #expect(names(layout.gridWallets) == ["telegram", "w2", "w1", "gramwallet"])
    }
}
