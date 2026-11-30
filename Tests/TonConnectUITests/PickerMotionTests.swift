import Foundation
import Testing
@testable import TonConnectUI

/// The numbers and rules of the picker's motion. Nothing here waits on a clock:
/// the schedules are functions of elapsed time, asked about chosen moments.
struct PickerMotionTests {

    private func isClose(_ value: Double?, _ expected: Double, tolerance: Double = 1e-4) -> Bool {
        guard let value else { return false }
        return abs(value - expected) < tolerance
    }

    // MARK: - timings (upstream 6.0.0)

    @Test func testTimingsFollowUpstream() {
        #expect(PickerMotion.pressDuration == 0.2)
        #expect(PickerMotion.resizeDuration == 0.42)
        #expect(PickerMotion.fadeOutDuration == 0.2)
        #expect(PickerMotion.fadeInDelay == 0.1)
        #expect(PickerMotion.foldDuration == 0.26)
        #expect(PickerMotion.toggleIconsFadeDuration == 0.24)
        #expect(TimingCurve.standard == TimingCurve(x1: 0.4, y1: 0, x2: 0.2, y2: 1))
        #expect(TimingCurve.easeOut == TimingCurve(x1: 0, y1: 0, x2: 0.58, y2: 1))
    }

    @Test func testPressScalesFollowUpstreamTouchValues() {
        #expect(PressScale.fullWidthButton == 0.96)
        #expect(PressScale.walletTile == 0.92)
        #expect(PressScale.headerButton == 0.92)
        #expect(PressScale.smallButton == 0.92)
        #expect(PressScale.none == 1)
    }

    // MARK: - timing curve

    @Test func testTimingCurveStartsAtZeroAndEndsAtOne() {
        for curve in [TimingCurve.standard, .easeOut] {
            #expect(curve.progress(at: 0) == 0)
            #expect(curve.progress(at: 1) == 1)
            #expect(curve.progress(at: -1) == 0)
            #expect(curve.progress(at: 2) == 1)
        }
    }

    @Test func testLinearControlPointsGiveLinearProgress() {
        let linear = TimingCurve(x1: 1.0 / 3, y1: 1.0 / 3, x2: 2.0 / 3, y2: 2.0 / 3)
        for fraction in stride(from: 0.1, through: 0.9, by: 0.1) {
            #expect(isClose(linear.progress(at: fraction), fraction))
        }
    }

    @Test func testEaseOutRunsAheadOfTimeAndNeverGoesBack() {
        var previous = 0.0
        for step in 1..<100 {
            let fraction = Double(step) / 100
            let progress = TimingCurve.easeOut.progress(at: fraction)
            #expect(progress > fraction)
            #expect(progress >= previous)
            previous = progress
        }
    }

    @Test func testStandardCurveStartsGentlyAndSettlesSoftly() {
        #expect(TimingCurve.standard.progress(at: 0.1) < 0.1)
        #expect(TimingCurve.standard.progress(at: 0.9) > 0.9)
    }

    // MARK: - shine schedule

    @Test func testConnectButtonShineCrossesTwiceTwoSecondsApartThenStops() {
        let shine = ShineSchedule.connectButton
        #expect(shine.position(at: 0) == nil)
        #expect(shine.position(at: 0.59) == nil)
        #expect(isClose(shine.position(at: 0.6), -1))
        #expect(isClose(shine.position(at: 0.6 + 0.75 - 1e-9), 1))
        #expect(shine.position(at: 0.6 + 0.75) == nil)   // parked off the button
        #expect(shine.position(at: 2.5) == nil)
        #expect(isClose(shine.position(at: 2.6), -1))    // the second pass, one cycle later
        #expect(shine.position(at: 2.6 + 0.75) == nil)
        #expect(shine.position(at: 4.6) == nil)          // no third pass
        #expect(shine.position(at: 60) == nil)
        #expect(isClose(shine.end, 3.35))
    }

    @Test func testWalletIconShineCrossesTwiceThreeSecondsApartThenStops() {
        let shine = ShineSchedule.walletIcon
        #expect(shine.position(at: 1.49) == nil)
        #expect(isClose(shine.position(at: 1.5), -1))
        #expect(shine.position(at: 1.5 + 0.75) == nil)
        #expect(isClose(shine.position(at: 4.5), -1))
        #expect(shine.position(at: 7.5) == nil)
        #expect(isClose(shine.end, 5.25))
    }

    @Test func testShinePassEasesOut() {
        let shine = ShineSchedule.connectButton
        let middle = shine.position(at: 0.6 + 0.375)
        // Half-way through the pass the band is already past the middle of the button.
        #expect((middle ?? -1) > 0)
        #expect(isClose(middle, -1 + 2 * TimingCurve.easeOut.progress(at: 0.5)))
    }

    @Test func testBothPassesOfShineMoveAlike() {
        let shine = ShineSchedule.connectButton
        for into in stride(from: 0.0, to: 0.75, by: 0.05) {
            let first = shine.position(at: shine.delay + into)
            let second = shine.position(at: shine.delay + shine.cycle + into)
            #expect(isClose(first, second ?? .nan, tolerance: 1e-6))
        }
    }

    @Test func testShineWithNoPassesNeverShows() {
        let never = ShineSchedule(delay: 0, cycle: 2, passDuration: 0.75, passes: 0)
        #expect(never.position(at: 0) == nil)
        #expect(never.position(at: 1) == nil)
    }

    // MARK: - waiting ring

    @Test func testRingLapSlowsDownWithReduceMotion() {
        #expect(PickerMotion.ringLapDuration(reduceMotion: false) == 1.4)
        #expect(PickerMotion.ringLapDuration(reduceMotion: true) == 4)
        #expect(PickerMotion.ringSegmentLength == 0.24)
    }

    @Test func testRingSegmentIsOnePieceAwayFromOutlineStart() {
        let ranges = PickerMotion.ringSegmentRanges(phase: 0.25, length: 0.24)
        #expect(ranges.count == 1)
        #expect(isClose(ranges.first?.lowerBound, 0.25))
        #expect(isClose(ranges.first?.upperBound, 0.49))
    }

    @Test func testRingSegmentCarriesOnAcrossOutlineStart() {
        let ranges = PickerMotion.ringSegmentRanges(phase: 0.9, length: 0.24)
        #expect(ranges.count == 2)
        #expect(isClose(ranges.first?.lowerBound, 0.9))
        #expect(ranges.first?.upperBound == 1)
        #expect(ranges.last?.lowerBound == 0)
        #expect(isClose(ranges.last?.upperBound, 0.14))
    }

    @Test func testRingSegmentKeepsItsLengthAllTheWayRound() {
        for step in 0...100 {
            let ranges = PickerMotion.ringSegmentRanges(phase: Double(step) / 100, length: 0.24)
            let covered = ranges.reduce(0) { $0 + $1.upperBound - $1.lowerBound }
            #expect(isClose(covered, 0.24))
        }
    }

    @Test func testRingSegmentAtFullLapIsBackAtStart() {
        let ranges = PickerMotion.ringSegmentRanges(phase: 1, length: 0.24)
        #expect(ranges.count == 1)
        #expect(isClose(ranges.first?.lowerBound, 0))
    }

    // MARK: - which icons glow and shine

    @Test func testGramWalletTileInRowGlowsAndShines() throws {
        let wallets = try RankFixtures.wallets([("telegram", nil), ("gramwallet", nil), ("tonkeeper", nil)])
        let layout = WalletPickerHomeLayout(wallets: wallets, showsSecondaryButton: false)
        let gram = try #require(layout.rowWallets.first { $0.appName == "gramwallet" })
        #expect(layout.rowIconEffects(for: gram) == .init(glows: true, shines: true))
    }

    @Test func testOrdinaryTileInRowHasNoEffects() throws {
        let wallets = try RankFixtures.wallets([("telegram", nil), ("gramwallet", nil), ("tonkeeper", nil)])
        let layout = WalletPickerHomeLayout(wallets: wallets, showsSecondaryButton: false)
        let keeper = try #require(layout.rowWallets.first { $0.appName == "tonkeeper" })
        #expect(layout.rowIconEffects(for: keeper) == .init())
    }

    @Test func testGridShinesGramWalletAndTelegramWithoutGlowBesideTelegram() throws {
        let wallets = try RankFixtures.wallets([("telegram", nil), ("gramwallet", nil), ("tonkeeper", nil)])
        let layout = WalletPickerHomeLayout(wallets: wallets, showsSecondaryButton: false)
        let effects = Dictionary(uniqueKeysWithValues: layout.gridWallets.map {
            ($0.appName, layout.gridIconEffects(for: $0))
        })
        #expect(effects["gramwallet"] == .init(glows: false, shines: true))
        #expect(effects["telegram"] == .init(glows: false, shines: true))
        #expect(effects["tonkeeper"] == .init())
    }

    @Test func testGridGlowsGramWalletWhenTelegramIsAbsent() throws {
        let wallets = try RankFixtures.wallets([("gramwallet", nil), ("tonkeeper", nil)])
        let layout = WalletPickerHomeLayout(wallets: wallets, showsSecondaryButton: false)
        let gram = try #require(layout.gridWallets.first { $0.appName == "gramwallet" })
        #expect(layout.gridIconEffects(for: gram) == .init(glows: true, shines: true))
    }

    @Test func testGramWalletButtonShinesFaintlyUnlessTransparent() throws {
        let filled = try #require(try RankFixtures.wallets([("gramwallet", nil)]).first)
        let transparent = try #require(try RankFixtures.decode(
            [RankFixtures.json(appName: "gramwallet", ui: #"{ "isButtonTransparent": true }"#)]).first)
        #expect(WalletPickerHomeLayout.secondaryButtonShines(filled))
        #expect(!WalletPickerHomeLayout.secondaryButtonShines(transparent))
        #expect(WalletPickerHomeLayout.secondaryButtonShineOpacity == 0.085)
    }
}
