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
    private let start = SuccessWave.startRadius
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

    // MARK: - inhale and exhale

    @Test func testBadgeIsSqueezedUntilTheWaveLeavesThenSwellsAndSettles() {
        #expect(SuccessMorph.badgeScaleTarget(at: -0.1) == 1)
        #expect(SuccessMorph.badgeScaleTarget(at: 0) == SuccessMorph.inhaleScale)
        #expect(SuccessMorph.badgeScaleTarget(at: SuccessMorph.waveDelay - 0.01) == SuccessMorph.inhaleScale)
        #expect(SuccessMorph.badgeScaleTarget(at: SuccessMorph.waveDelay) == SuccessMorph.exhaleScale)
        let settling = SuccessMorph.waveDelay + SuccessMorph.exhaleRiseDuration
        #expect(SuccessMorph.badgeScaleTarget(at: settling - 0.01) == SuccessMorph.exhaleScale)
        #expect(SuccessMorph.badgeScaleTarget(at: settling) == 1)
        #expect(SuccessMorph.badgeScaleTarget(at: 5) == 1)
    }

    @Test func testInhaleAndExhaleAreSmallAndOverBeforeTheGlowIsGone() {
        // A squeeze and a push that are felt, but not a bounce.
        #expect(SuccessMorph.inhaleScale < 0.9)
        #expect(SuccessMorph.inhaleScale >= 0.75)
        #expect(SuccessMorph.exhaleScale > 1.06)
        #expect(SuccessMorph.exhaleScale <= 1.15)
        #expect(SuccessMorph.exhaleSettleDamping >= 0.7)
        #expect(SuccessMorph.exhaleEnd < SuccessWave.duration)
    }

    @Test func testPendingTextsAreDrawnUpTowardsTheIconAndTheTitleComesOutDownwards() {
        #expect(SuccessMorph.pullInScale < 1)
        #expect(SuccessMorph.pendingTextPullOffset < 0)
        // The button is farther from the icon than the texts are.
        #expect(SuccessMorph.openWalletPullOffset < SuccessMorph.pendingTextPullOffset)
        #expect(SuccessMorph.pendingTextFadeDuration <= SuccessMorph.gatherDuration)
        // The title starts nearer the badge and smaller, and ends in its place.
        #expect(SuccessMorph.titleEmergeOffset < 0)
        #expect(SuccessMorph.titleEmergeScale < 1)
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

    @Test func testWaveStartsOnTheRoundRingOfTheSuccessBadge() {
        let ring = WalletStatusIconMetrics.ringSize / 2 * WalletStatusIconMetrics.successScale
        #expect(SuccessWave.startRadius == ring)
        // The success disc is a circle, a little smaller than the icon was.
        #expect(WalletStatusIconMetrics.iconRadius(round: true) == WalletStatusIconMetrics.iconSize / 2)
        #expect(WalletStatusIconMetrics.iconRadius(round: false) == WalletStatusIconMetrics.iconRadius)
        #expect(WalletStatusIconMetrics.ringRadius(round: true) == WalletStatusIconMetrics.ringSize / 2)
        #expect(WalletStatusIconMetrics.successScale < 1)
        #expect(WalletStatusIconMetrics.successScale >= 0.8)
    }

    // MARK: - the dots

    @Test func testDotsAreTheSameOnEveryRunAndWithinTheirRanges() {
        let dots = SuccessDots.make(count: SuccessDots.count, seed: SuccessDots.seed)
        #expect(dots == SuccessDots.dots)
        #expect(dots.count == SuccessDots.count)
        #expect(SuccessDots.make(count: 20, seed: 1) != SuccessDots.make(count: 20, seed: 2))
        for dot in dots {
            #expect(SuccessDots.haloRadius.contains(dot.haloRadius))
            #expect(SuccessDots.gatherDistance.contains(dot.gatherDistance))
            #expect(SuccessDots.flingDistance.contains(dot.flingDistance))
            #expect(SuccessDots.diameter.contains(dot.diameter))
            #expect(SuccessDots.brightness.contains(dot.brightness))
            #expect(SuccessDots.drift.contains(dot.drift))
            #expect(SuccessDots.lag.contains(dot.lag))
        }
    }

    private func distance(_ placement: SuccessDots.Placement) -> Double {
        let x = Double(placement.offset.width)
        let y = Double(placement.offset.height)
        return (x * x + y * y).squareRoot()
    }

    @Test func testDotsAreAbsentBeforeTheyGatherAndAfterTheGlowIsGone() throws {
        let dot = try #require(SuccessDots.dots.first)
        #expect(SuccessDots.placement(of: dot, at: 0) == nil)
        #expect(SuccessDots.placement(of: dot, at: SuccessDots.gatherStart - 0.001) == nil)
        #expect(SuccessDots.placement(of: dot, at: SuccessDots.end) == nil)
        #expect(SuccessDots.end == SuccessWave.duration)
        #expect(SuccessDots.scatterStart == SuccessMorph.waveDelay)
    }

    @Test func testDotsGatherIntoTheHaloOnTheInhale() throws {
        for dot in SuccessDots.dots {
            let appearing = try #require(SuccessDots.placement(of: dot, at: SuccessDots.gatherStart))
            #expect(appearing.opacity == 0)
            #expect(isClose(distance(appearing), Double(dot.haloRadius + dot.gatherDistance), tolerance: 1e-3))
            let gathered = try #require(SuccessDots.placement(of: dot, at: SuccessDots.scatterStart - 0.0001))
            #expect(isClose(distance(gathered), Double(dot.haloRadius), tolerance: 0.1))
            #expect(isClose(gathered.opacity, dot.brightness, tolerance: 0.01))
            // On the way in a dot only comes nearer.
            let halfway = try #require(SuccessDots.placement(of: dot, at: SuccessDots.scatterStart / 2))
            #expect(distance(halfway) <= distance(appearing) + 1e-6)
            #expect(distance(halfway) >= distance(gathered) - 1e-6)
        }
    }

    @Test func testDotsAreThrownOutwardOnTheExhaleSlowingAndFading() throws {
        let span = SuccessDots.end - SuccessDots.scatterStart
        for dot in SuccessDots.dots {
            let early = try #require(SuccessDots.placement(of: dot, at: SuccessDots.scatterStart + span * 0.2))
            let middle = try #require(SuccessDots.placement(of: dot, at: SuccessDots.scatterStart + span * 0.4))
            let late = try #require(SuccessDots.placement(of: dot, at: SuccessDots.scatterStart + span * 0.6))
            let last = try #require(SuccessDots.placement(of: dot, at: SuccessDots.end - 0.0001))
            #expect(distance(early) > Double(dot.haloRadius))
            #expect(distance(middle) > distance(early))
            #expect(distance(late) > distance(middle))
            // Slowing: each equal stretch of time takes it less far.
            #expect(distance(late) - distance(middle) < distance(middle) - distance(early))
            #expect(isClose(distance(last), Double(dot.haloRadius + dot.flingDistance), tolerance: 0.1))
            #expect(middle.opacity < early.opacity)
            #expect(late.opacity < middle.opacity)
            #expect(last.opacity < 0.001)
        }
    }

    @Test func testDotsKeepToTheIconWhileItTravels() {
        let waiting = CGPoint(x: 200, y: 100)
        let badge = CGPoint(x: 200, y: 150)
        #expect(SuccessDots.center(at: -1, from: waiting, to: badge) == waiting)
        #expect(SuccessDots.center(at: 0, from: waiting, to: badge) == waiting)
        let midway = SuccessDots.center(at: SuccessMorph.gatherDuration / 2, from: waiting, to: badge)
        #expect(midway.y > waiting.y)
        #expect(midway.y < badge.y)
        #expect(SuccessDots.center(at: SuccessMorph.gatherDuration, from: waiting, to: badge) == badge)
        #expect(SuccessDots.center(at: 1, from: waiting, to: badge) == badge)
    }

    // MARK: - the uneven landing

    private func strips(on edge: SuccessWaveLanding.Edge, time: TimeInterval = 0.4,
                        fadeFraction: Double = 0) -> [SuccessWaveLanding.Strip] {
        (0..<40).map { index in
            SuccessWaveLanding.strip(on: edge, at: (Double(index) + 0.5) / 40, time: time, fadeFraction: fadeFraction)
        }
    }

    private func meanDepth(_ strips: [SuccessWaveLanding.Strip]) -> Double {
        strips.reduce(0.0) { $0 + Double($1.depth) } / Double(strips.count)
    }

    @Test func testLandingStripsStayWithinBounds() {
        for edge in SuccessWaveLanding.Edge.allCases {
            for time in [0.0, 0.3, 0.7, 1.0] {
                for strip in strips(on: edge, time: time, fadeFraction: time) {
                    #expect(strip.depth > 0)
                    #expect(strip.depth < 2.6)
                    #expect(strip.strength >= 0)
                    #expect(strip.strength <= 1)
                }
            }
        }
        for position in stride(from: 0.0, through: 1.0, by: 0.05) {
            let value = SuccessWaveLanding.wobble(along: position, time: 0.37, phase: 1.1)
            #expect(abs(value) <= 1)
        }
    }

    @Test func testLandingIsUnevenAlongAnEdgeAndMovesWithTime() {
        let bottom = strips(on: .bottom)
        let depths = bottom.map { Double($0.depth) }
        let shallowest = depths.min() ?? 0
        let deepest = depths.max() ?? 0
        #expect(deepest - shallowest > 0.3)
        // The same place a moment later is not the same depth.
        #expect(strips(on: .bottom, time: 0.6) != bottom)
        // The same place and moment is always the same: nothing random per frame.
        #expect(strips(on: .bottom) == bottom)
    }

    @Test func testLandingPoolsAtTheBottomCornersAndIsWeakestOnTop() {
        // Averaged over a turn of the wobble, the corners are deeper than the middle.
        var corner = 0.0
        var middle = 0.0
        for step in 0..<20 {
            let time = Double(step) * 0.1
            corner += Double(SuccessWaveLanding.strip(on: .bottom, at: 0.02, time: time, fadeFraction: 0).depth)
            middle += Double(SuccessWaveLanding.strip(on: .bottom, at: 0.5, time: time, fadeFraction: 0).depth)
        }
        #expect(corner > middle + 20 * 0.25)
        let top = strips(on: .top)
        let bottom = strips(on: .bottom)
        #expect(meanDepth(top) < meanDepth(bottom))
        let topStrength = top.map(\.strength).max() ?? 1
        let bottomStrength = bottom.map(\.strength).min() ?? 0
        #expect(topStrength < bottomStrength)
    }

    @Test func testLandingClimbsTheLeadingSideHigherAndSinksBack() {
        #expect(SuccessWaveLanding.leadingClimb > SuccessWaveLanding.trailingClimb)
        #expect(meanDepth(strips(on: .leading)) > meanDepth(strips(on: .trailing)))
        // At the foot of a side the glow is at its strongest, above the climb at its weakest.
        let foot = SuccessWaveLanding.strip(on: .leading, at: 0.02, time: 0.4, fadeFraction: 0)
        let above = SuccessWaveLanding.strip(on: .trailing, at: 0.98, time: 0.4, fadeFraction: 0)
        #expect(foot.strength > above.strength)
        #expect(SuccessWaveLanding.climbShare(fadeFraction: 0) == 1)
        #expect(SuccessWaveLanding.climbShare(fadeFraction: 1) == SuccessWaveLanding.sunkClimb)
        #expect(meanDepth(strips(on: .leading, fadeFraction: 1)) < meanDepth(strips(on: .leading, fadeFraction: 0)))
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
