import Foundation
import SwiftUI
import Testing
@testable import TonConnectUI

/// The schedule and geometry of a success on the operation sheet: the icon's
/// morph into the badge and the wave that leaves it. Nothing here waits on a
/// clock: both are functions of elapsed time, asked about chosen moments.
struct SuccessWaveTests {

    private func isClose(_ value: Double, _ expected: Double, tolerance: Double = 1e-6) -> Bool {
        abs(value - expected) < tolerance
    }

    private let reach: CGFloat = 300
    private let start = SuccessWave.startRadius(roundRing: true)
    /// A moment after the ring has landed (the sum itself is not exact in binary).
    private let justLanded = SuccessWave.delay + SuccessWave.travelDuration + 0.0001
    /// Where the ring ends: past the farthest corner, so the glow behind it covers the corner.
    private var landing: CGFloat { reach + SuccessWave.glowRevealFeather }

    // MARK: - timings

    @Test func testWaveStartsWhenTheIconArrivesAndEndsBeforeTheSheetDismissesItself() {
        #expect(SuccessWave.delay == SuccessMorph.gatherDuration)
        #expect(SuccessWave.travelDuration == 0.6)
        #expect(SuccessWave.glowFadeDuration == 0.4)
        #expect(isClose(SuccessWave.duration, 1.3))
        // The sheet clears a success 1.8s after it appears.
        #expect(SuccessWave.duration <= 1.8 - 0.4)
    }

    // MARK: - the morph's phases

    @Test func testMorphPhasesFollowTheApprovedSequence() {
        #expect(SuccessMorph.gatherDuration == 0.3)
        // The pending texts are gone before the icon arrives.
        #expect(SuccessMorph.pendingTextFadeDuration < SuccessMorph.gatherDuration)
        // The picture starts dissolving and the checkmark starts while the icon travels.
        #expect(SuccessMorph.fillDelay > 0)
        #expect(SuccessMorph.fillDelay < SuccessMorph.gatherDuration)
        #expect(SuccessMorph.checkmarkDelay >= SuccessMorph.fillDelay)
        #expect(SuccessMorph.checkmarkDelay < SuccessMorph.gatherDuration)
        #expect(isClose(SuccessMorph.morphEnd, 0.4))
        // The wave and the haptic leave as the icon arrives.
        #expect(SuccessMorph.waveDelay == SuccessMorph.gatherDuration)
        #expect(SuccessMorph.hapticDelay(reduceMotion: false) == SuccessMorph.waveDelay)
        // The title comes in after the wave has left, and is in well before the glow is gone.
        #expect(SuccessMorph.titleDelay >= SuccessMorph.waveDelay)
        #expect(isClose(SuccessMorph.titleDelay + SuccessMorph.titleFadeDuration, 0.6))
        #expect(SuccessMorph.titleDelay + SuccessMorph.titleFadeDuration < SuccessWave.duration)
    }

    @Test func testReduceMotionDropsTheTravelAndTheHapticDelay() {
        #expect(SuccessMorph.gather(reduceMotion: true) == nil)
        #expect(SuccessMorph.gather(reduceMotion: false) != nil)
        #expect(SuccessMorph.hapticDelay(reduceMotion: true) == 0)
    }

    @Test func testClosedRingSegmentCoversTheWholeOutlineWhereverItStarts() {
        for phase in [0.0, 0.3, 0.99] {
            let ranges = PickerMotion.ringSegmentRanges(phase: phase, length: 1)
            let covered = ranges.reduce(0.0) { $0 + ($1.upperBound - $1.lowerBound) }
            #expect(isClose(covered, 1))
        }
    }

    // MARK: - where the wave starts

    @Test func testWaveStartsOnARoundRing() {
        #expect(SuccessWave.startRadius(roundRing: true) == WalletStatusIconMetrics.ringSize / 2)
    }

    @Test func testWaveStartsBetweenTheSidesAndCornersOfARoundedSquareRing() {
        let halfSide = Double(WalletStatusIconMetrics.ringSize / 2)
        let radius = Double(SuccessWave.startRadius(roundRing: false))
        #expect(radius > halfSide)
        // Never farther than 3pt from the ring: its sides and its corners.
        #expect(radius - halfSide < 3)
        let corner = Double(WalletStatusIconMetrics.ringRadius(round: false))
        let toCorner = (halfSide - corner) * 2.0.squareRoot() + corner
        #expect(toCorner - radius < 3)
        #expect(toCorner > radius)
    }

    // MARK: - geometry

    @Test func testReachRadiusIsTheDistanceToTheFarthestCorner() {
        let size = CGSize(width: 400, height: 360)
        // Nearer the top-left: the farthest corner is the bottom-right one, 300 by 400 away.
        let radius = SuccessWave.reachRadius(from: CGPoint(x: 100, y: -40), in: size)
        #expect(isClose(Double(radius), 500))
        // Nearer the bottom-right: the farthest corner is the top-left one.
        let mirrored = SuccessWave.reachRadius(from: CGPoint(x: 300, y: 400), in: size)
        #expect(isClose(Double(mirrored), 500))
    }

    @Test func testReachRadiusFromTheMiddleIsHalfTheDiagonal() {
        let radius = SuccessWave.reachRadius(from: CGPoint(x: 30, y: 40), in: CGSize(width: 60, height: 80))
        #expect(isClose(Double(radius), 50))
    }

    // MARK: - schedule

    @Test func testNothingIsDrawnBeforeTheDelayAndAfterTheEnd() {
        #expect(SuccessWave.frame(at: 0, from: start, reach: reach) == nil)
        #expect(SuccessWave.frame(at: SuccessWave.delay - 0.01, from: start, reach: reach) == nil)
        #expect(SuccessWave.frame(at: SuccessWave.duration, from: start, reach: reach) == nil)
        #expect(SuccessWave.frame(at: 5, from: start, reach: reach) == nil)
    }

    @Test func testRingStartsOnTheBadgeAtFullStrength() {
        let frame = SuccessWave.frame(at: SuccessWave.delay, from: start, reach: reach)
        #expect(frame == SuccessWave.Frame(radius: start, waveOpacity: 1, glowOpacity: 1))
    }

    @Test func testRingOnlyGrowsAndEndsPastTheFarthestCorner() throws {
        var previous = start
        for step in 1..<60 {
            let elapsed = SuccessWave.delay + SuccessWave.travelDuration * Double(step) / 60
            let frame = try #require(SuccessWave.frame(at: elapsed, from: start, reach: reach))
            #expect(frame.radius >= previous)
            #expect(frame.radius <= landing)
            previous = frame.radius
        }
        let landed = try #require(SuccessWave.frame(at: justLanded, from: start, reach: reach))
        #expect(landed.radius == landing)
    }

    @Test func testRingFadesOverTheEndOfItsTravel() throws {
        let fadeStart = SuccessWave.delay + SuccessWave.travelDuration * SuccessWave.waveFadeStart
        let before = try #require(SuccessWave.frame(at: fadeStart - 0.01, from: start, reach: reach))
        #expect(before.waveOpacity == 1)
        let fadeMiddle = SuccessWave.travelDuration * (1 + SuccessWave.waveFadeStart) / 2
        let halfway = try #require(SuccessWave.frame(at: SuccessWave.delay + fadeMiddle, from: start, reach: reach))
        #expect(isClose(halfway.waveOpacity, 0.5))
        let landed = try #require(SuccessWave.frame(at: justLanded, from: start, reach: reach))
        #expect(landed.waveOpacity == 0)
    }

    @Test func testGlowHoldsWhileTheRingTravelsThenFades() throws {
        let travelling = try #require(SuccessWave.frame(at: SuccessWave.delay + 0.3, from: start, reach: reach))
        #expect(travelling.glowOpacity == 1)
        let fadeMiddle = SuccessWave.delay + SuccessWave.travelDuration + SuccessWave.glowFadeDuration / 2
        let halfway = try #require(SuccessWave.frame(at: fadeMiddle, from: start, reach: reach))
        #expect(isClose(halfway.glowOpacity, 0.5))
        #expect(halfway.waveOpacity == 0)
        #expect(halfway.radius == landing)
        let last = try #require(SuccessWave.frame(at: SuccessWave.duration - 0.001, from: start, reach: reach))
        #expect(last.glowOpacity < 0.01)
    }

    @Test func testReachInsideTheBadgeKeepsTheRingNextToTheBadge() throws {
        let frame = try #require(SuccessWave.frame(at: SuccessWave.delay + 0.3, from: start, reach: 10))
        #expect(frame.radius > start)
        #expect(frame.radius <= start + SuccessWave.glowRevealFeather)
    }

    // MARK: - colour schemes

    @Test func testLightSchemeLaysTheGreenOverAndDarkAddsIt() {
        #expect(SuccessWave.Style.style(for: .dark) == .dark)
        #expect(SuccessWave.Style.style(for: .light) == .light)
        #expect(SuccessWave.Style.dark.isAdditive)
        #expect(!SuccessWave.Style.light.isAdditive)
        // No white in the rim on a light sheet: it would vanish into it.
        #expect(SuccessWave.Style.light.coreWhiteness == 0)
    }
}
