import Foundation
import Testing
import TonConnectUI

@MainActor
struct WalletsListLoaderTests {

    private func makeTempDirectory() throws -> URL {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("wallets-loader-tests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    @Test func testLoadWithEmptyCacheFallsBackToBundledSnapshotInstantly() throws {
        let loader = WalletsListLoader(cacheDirectory: try makeTempDirectory())
        loader.load()
        // Assert right after load(): the network Task has not had the MainActor yet — no race.
        #expect(!loader.wallets.isEmpty)
        let allApplicable = loader.wallets.allSatisfy(\.isApplicableOnIOS)
        #expect(allApplicable)
    }

    /// The bundled snapshot is the real registry of 2026-11-28 (config.ton.org).
    /// The decoder must take it whole and the iOS filter must leave a sizeable
    /// list, not the handful a half-failed decode would. The bound is loose on purpose: the snapshot is refreshed by hand
    /// and the count drifts with the registry.
    @Test func testBundledSnapshotDecodesIntoAtLeastThirtyIOSWallets() throws {
        let loader = WalletsListLoader(cacheDirectory: try makeTempDirectory())
        loader.load()
        #expect(loader.wallets.count >= 30)
        let names = Set(loader.wallets.map(\.appName))
        #expect(names.isSuperset(of: ["telegram-wallet", "tonkeeper", "telegram", "gramwallet"]))
        #expect(Set(loader.wallets.map(\.appName)).count == loader.wallets.count, "app_name is unique")
    }

    @Test func testLoadPrefersDiskCacheOverSnapshot() throws {
        let dir = try makeTempDirectory()
        try Data(WalletsListFixtures.threeWallets.utf8)
            .write(to: dir.appendingPathComponent("tonconnect-wallets-registry.json"))
        let loader = WalletsListLoader(cacheDirectory: dir)
        loader.load()
        #expect(loader.wallets.count == 1) // the fixture: exactly 1 applicable
        #expect(loader.wallets.first?.appName == "tonkeeper")
    }

    @Test func testLoadIgnoresAndRemovesTheCacheFileOfEarlierVersions() throws {
        let dir = try makeTempDirectory()
        let retired = dir.appendingPathComponent("tonconnect-wallets-v2.json")
        try Data(WalletsListFixtures.threeWallets.utf8).write(to: retired)
        let loader = WalletsListLoader(cacheDirectory: dir)
        loader.load()
        #expect(loader.wallets.count >= 30) // the snapshot, not the one-wallet fixture
        #expect(!FileManager.default.fileExists(atPath: retired.path))
    }

    @Test func testLoadWithCorruptedCacheFallsBackToSnapshot() throws {
        let dir = try makeTempDirectory()
        try Data("not json at all".utf8)
            .write(to: dir.appendingPathComponent("tonconnect-wallets-registry.json"))
        let loader = WalletsListLoader(cacheDirectory: dir)
        loader.load()
        #expect(!loader.wallets.isEmpty) // a corrupt cache → the snapshot saved us (V5)
    }
}
