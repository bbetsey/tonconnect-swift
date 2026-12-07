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

    @Test func testWaveStartsWhenTheIconArrivesAndItsGlowOutlastsTheSheetDismissingItself() throws {
        #expect(SuccessWave.delay == SuccessMorph.gatherDuration)
        #expect(SuccessWave.travelDuration == 0.6)
        #expect(SuccessWave.glowFadeDuration == 1.25)
        #expect(isClose(SuccessWave.duration, 2.15))
        // The sheet clears a success 1.8s after it appears: the ring has
        // landed by then and part of the glow is still there.
        #expect(SuccessWave.delay + SuccessWave.travelDuration < 1.8)
        let leaving = try #require(SuccessWave.frame(at: 1.8, from: start, reach: reach))
        #expect(leaving.waveOpacity == 0)
        #expect(leaving.glowOpacity > 0.2)
        #expect(leaving.glowOpacity < 0.4)
    }

    // MARK: - the morph's phases

    @Test func testMorphPhasesFollowTheApprovedSequence() {
        #expect(SuccessMorph.gatherDuration == 0.3)
        // The pending texts are gone before the icon arrives.
        #expect(SuccessMorph.pendingTextFadeDuration < SuccessMorph.gatherDuration)
        // The picture starts dissolving while the icon travels; an outcome's
        // glyph shows once the wave has left, and a success's checkmark once
        // the disc has burst out.
        #expect(SuccessMorph.fillDelay > 0)
        #expect(SuccessMorph.fillDelay < SuccessMorph.gatherDuration)
        #expect(SuccessMorph.checkmarkDelay == SuccessMorph.waveDelay)
        #expect(isClose(SuccessMorph.successCheckmarkDelay,
                        SuccessMorph.waveDelay + SuccessMorph.exhaleRiseDuration))
        #expect(isClose(SuccessMorph.morphEnd, 0.61))
        // The wave and the haptic leave as the icon arrives.
        #expect(SuccessMorph.waveDelay == SuccessMorph.gatherDuration)
        #expect(SuccessMorph.hapticDelay(reduceMotion: false) == SuccessMorph.waveDelay)
        // The title comes in after the wave has left, and is in well before the glow is gone.
        #expect(SuccessMorph.titleDelay >= SuccessMorph.waveDelay)
        #expect(isClose(SuccessMorph.titleDelay + SuccessMorph.titleFadeDuration, 0.6))
        #expect(SuccessMorph.titleDelay + SuccessMorph.titleFadeDuration < SuccessWave.duration)
    }

    // MARK: - inhale and exhale

    @Test func testBadgeWindsDownUntilTheWaveLeavesThenBurstsOutAndSettles() {
        #expect(SuccessMorph.badgeScaleTarget(at: -0.1) == 1)
        #expect(SuccessMorph.badgeScaleTarget(at: 0) == SuccessMorph.collapseScale)
        #expect(SuccessMorph.badgeScaleTarget(at: SuccessMorph.waveDelay - 0.01) == SuccessMorph.collapseScale)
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

    @Test func testSuccessWindsDownToASmallGreenDiscInOneWholeTurn() {
        // Small, but still a disc and not a point.
        #expect(SuccessMorph.collapseScale < 0.35)
        #expect(SuccessMorph.collapseScale >= 0.2)
        // A whole turn leaves the disc upright for its checkmark.
        #expect(SuccessMorph.collapseTurn.truncatingRemainder(dividingBy: 360) == 0)
        // The picture has turned green by the time the disc bursts out.
        #expect(isClose(SuccessMorph.successFillDelay + SuccessMorph.successFillDuration, SuccessMorph.waveDelay))
    }

    @Test func testPendingTextsAreDrawnUpTowardsTheIconAndTheTitleComesOutDownwards() {
        #expect(SuccessMorph.pullInScale < 1)
        #expect(SuccessMorph.pendingTextPullOffset < 0)
        // The button is gone before the texts reach the icon.
        #expect(SuccessMorph.openWalletFadeDuration < SuccessMorph.pendingTextFadeDuration)
        #expect(SuccessMorph.pendingTextFadeDuration <= SuccessMorph.gatherDuration)
        // The title starts nearer the badge and smaller, and ends in its place.
        #expect(SuccessMorph.titleEmergeOffset < 0)
        #expect(SuccessMorph.titleEmergeScale < 1)
    }

    @Test func testSuctionTakesTheEndsOfAViewAheadOfItsMiddle() {
        // The middle goes at the view's own pace, the ends ahead of it.
        #expect(Suction.localProgress(0.3, distance: 0) == 0.3)
        #expect(Suction.localProgress(0.3, distance: 1) > Suction.localProgress(0.3, distance: 0.5))
        #expect(Suction.localProgress(0.3, distance: 0.5) > 0.3)
        // Nothing is ahead at rest, nothing goes past the point, all of it arrives.
        #expect(Suction.localProgress(0, distance: 1) == 0)
        #expect(Suction.localProgress(0.9, distance: 1) == 1)
        #expect(Suction.localProgress(1, distance: 0) == 1)
        // A strip is whole at rest and gone on arrival.
        #expect(Suction.opacity(localProgress: 0) == 1)
        #expect(Suction.opacity(localProgress: 1) == 0)
    }

    @Test func testSuctionCutsAViewIntoABoundedNumberOfStrips() {
        #expect(Suction.stripCount(width: 0) == 1)
        #expect(Suction.stripCount(width: 12) == 3)
        #expect(Suction.stripCount(width: 10_000) == Suction.maxStrips)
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
        #expect(isClose(SuccessDots.end, SuccessWave.duration))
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
        #expect(corner > middle + 20 * SuccessWaveLanding.cornerPoolDepth / 2)
        let top = strips(on: .top)
        let bottom = strips(on: .bottom)
        #expect(meanDepth(top) < meanDepth(bottom))
        let topStrength = top.reduce(0.0) { $0 + $1.strength } / Double(top.count)
        let bottomStrength = bottom.reduce(0.0) { $0 + $1.strength } / Double(bottom.count)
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

    // MARK: - the collision with the walls

    /// The operation sheet as the wave meets it on a phone: the badge above
    /// the middle, so the top is hit first, then the sides, then the bottom.
    private let sheet = CGSize(width: 402, height: 394)
    private let badge = CGPoint(x: 201, y: 160)
    private var sheetReach: CGFloat { SuccessWave.reachRadius(from: badge, in: sheet) }
    private var walls: SuccessWaveCollision.Walls {
        SuccessWaveCollision.walls(from: badge, in: sheet, startRadius: start)
    }

    private func arrival(on wall: SuccessWaveCollision.Wall, along: CGFloat,
                         time: TimeInterval) throws -> SuccessWaveCollision.Arrival {
        let frame = try #require(SuccessWave.frame(at: SuccessWave.delay + time, from: start, reach: sheetReach))
        return SuccessWaveCollision.arrival(on: wall, along: along, time: time, radius: frame.radius,
                                            unevenness: 0, startRadius: start, reach: sheetReach)
    }

    @Test func testTravelTimeIsTheInverseOfTheRingsRadius() throws {
        for step in 0...12 {
            let time = SuccessWave.travelDuration * Double(step) / 12
            let frame = try #require(SuccessWave.frame(at: SuccessWave.delay + time, from: start, reach: reach))
            let back = SuccessWave.travelTime(toRadius: frame.radius, from: start, reach: reach)
            #expect(isClose(back, time, tolerance: 1e-4))
        }
        #expect(SuccessWave.travelTime(toRadius: start - 5, from: start, reach: reach) == 0)
        #expect(SuccessWave.travelTime(toRadius: landing + 100, from: start, reach: reach) == SuccessWave.travelDuration)
        for fraction in [0.0, 0.1, 0.37, 0.8, 1.0] {
            let progress = TimingCurve.easeOut.progress(at: fraction)
            #expect(isClose(TimingCurve.easeOut.fraction(atProgress: progress), fraction, tolerance: 1e-5))
        }
    }

    @Test func testEachWallIsHitAtItsOwnMomentTheNearestFirstAndHardest() {
        #expect(walls.top.distance == 160)
        #expect(walls.leading.distance == 201)
        #expect(walls.trailing.distance == 201)
        #expect(walls.bottom.distance == 234)
        #expect(SuccessWaveCollision.nearestWallDistance(from: badge, in: sheet) == 160)
        #expect(walls.top.impactTime > 0)
        #expect(walls.top.impactTime < walls.leading.impactTime)
        #expect(walls.leading.impactTime == walls.trailing.impactTime)
        #expect(walls.leading.impactTime < walls.bottom.impactTime)
        // All four are hit before the ring starts fading.
        #expect(walls.bottom.impactTime < SuccessWave.travelDuration * SuccessWave.waveFadeStart)
        #expect(walls.top.strength == 1)
        #expect(walls.leading.strength < 1)
        #expect(walls.bottom.strength < walls.leading.strength)
        #expect(walls.bottom.strength > 0.5)
        for edge in SuccessWaveCollision.Edge.allCases {
            #expect(walls[edge] == SuccessWaveCollision.wall(edge, from: badge, in: sheet, startRadius: start))
        }
    }

    @Test func testBoundaryDistanceFollowsTheSheetsRectangle() {
        func distance(_ angle: Double) -> Double {
            Double(SuccessWaveCollision.boundaryDistance(towards: angle, from: badge, in: sheet))
        }
        #expect(isClose(distance(0), 201))
        #expect(isClose(distance(.pi / 2), 234))
        #expect(isClose(distance(.pi), 201))
        #expect(isClose(distance(3 * .pi / 2), 160))
        // Towards the bottom trailing corner: the farthest point of the sheet.
        #expect(isClose(distance(atan2(234, 201)), Double(sheetReach), tolerance: 1e-6))
        for step in 0..<90 {
            let value = distance(2 * .pi * Double(step) / 90)
            #expect(value >= 160 - 1e-9)
            #expect(value <= Double(sheetReach) + 1e-9)
        }
    }

    @Test func testFrontNeverPassesAWallAndSlowsIntoIt() {
        let boundary: CGFloat = 200
        let squash = SuccessWaveCollision.squashWidth
        var previous: CGFloat = 0
        let step: CGFloat = 2
        var previousGain = step
        for radius in stride(from: CGFloat(0), through: 400, by: step) {
            let front = SuccessWaveCollision.frontDistance(radius: radius, boundary: boundary)
            #expect(front <= boundary)
            #expect(front <= radius)
            #expect(front >= previous)
            // It only ever slows.
            #expect(front - previous <= previousGain + 1e-9)
            if radius > 0 { previousGain = front - previous }
            previous = front
        }
        #expect(SuccessWaveCollision.frontDistance(radius: 100, boundary: boundary) == 100)
        #expect(SuccessWaveCollision.frontDistance(radius: boundary - squash, boundary: boundary) == boundary - squash)
        // Level with the wall it is still a little short of it; it rests on it a squash later.
        #expect(SuccessWaveCollision.frontDistance(radius: boundary, boundary: boundary) < boundary)
        #expect(SuccessWaveCollision.frontDistance(radius: boundary + squash, boundary: boundary) == boundary)
        #expect(SuccessWaveCollision.frontDistance(radius: 5000, boundary: boundary) == boundary)
        // A wall nearer than the squash is long: no overshoot, nothing negative.
        #expect(SuccessWaveCollision.frontDistance(radius: 50, boundary: 10) == 10)
        #expect(SuccessWaveCollision.frontDistance(radius: 50, boundary: 0) == 0)
    }

    @Test func testFrontOfAGrownRingIsTheSheetsOutline() {
        for step in 0..<SuccessWaveCollision.directions {
            let angle = 2 * Double.pi * Double(step) / Double(SuccessWaveCollision.directions)
            let boundary = SuccessWaveCollision.boundaryDistance(towards: angle, from: badge, in: sheet)
            let front = SuccessWaveCollision.frontDistance(radius: sheetReach + 100, boundary: boundary)
            let x = Double(badge.x + front * CGFloat(cos(angle)))
            let y = Double(badge.y + front * CGFloat(sin(angle)))
            let onSide = isClose(x, 0) || isClose(x, 402)
            let onTopOrBottom = isClose(y, 0) || isClose(y, 394)
            #expect(onSide || onTopOrBottom)
            #expect(x >= -1e-6 && x <= 402 + 1e-6 && y >= -1e-6 && y <= 394 + 1e-6)
        }
    }

    @Test func testRimDiesAwayOnceItRestsOnAWall() {
        let boundary: CGFloat = 200
        let rested = boundary + SuccessWaveCollision.squashWidth
        #expect(SuccessWaveCollision.rimShare(radius: 120, boundary: boundary) == 1)
        #expect(SuccessWaveCollision.rimShare(radius: rested, boundary: boundary) == 1)
        let soon = SuccessWaveCollision.rimShare(radius: rested + 10, boundary: boundary)
        let later = SuccessWaveCollision.rimShare(radius: rested + 60, boundary: boundary)
        #expect(soon < 1)
        #expect(later < soon)
        #expect(later < 0.15)
        #expect(later > 0)
    }

    @Test func testSpreadAlongAWallStartsAtTheImpactFastThenSlows() {
        let wall: CGFloat = 160
        #expect(SuccessWaveCollision.spread(radius: 100, wallDistance: wall) == 0)
        #expect(SuccessWaveCollision.spread(radius: wall, wallDistance: wall) == 0)
        let first = SuccessWaveCollision.spread(radius: wall + 10, wallDistance: wall)
        let second = SuccessWaveCollision.spread(radius: wall + 20, wallDistance: wall)
        let third = SuccessWaveCollision.spread(radius: wall + 30, wallDistance: wall)
        #expect(first > 50)
        #expect(second - first < first)
        #expect(third - second < second - first)
        // A 3-4-5 triangle, and the way back.
        #expect(isClose(Double(SuccessWaveCollision.spread(radius: 200, wallDistance: 160)), 120))
        #expect(isClose(Double(SuccessWaveCollision.arrivalRadius(wallDistance: 160, along: 120)), 200))
    }

    @Test func testGlowStartsAtThePointOfImpactAndRunsToTheCorners() throws {
        let top = walls.top
        // Before the impact there is nothing anywhere on the wall.
        #expect(try arrival(on: top, along: 0, time: top.impactTime - 0.02) == .none)
        #expect(try arrival(on: top, along: 150, time: top.impactTime - 0.02) == .none)
        // Just after it the point of impact is lit and a place far along is not.
        let soon = top.impactTime + 0.03
        #expect(try arrival(on: top, along: 0, time: soon).reveal > 0)
        #expect(try arrival(on: top, along: 190, time: soon) == .none)
        // It runs both ways alike, and reaches the corner in the end.
        #expect(try arrival(on: top, along: 60, time: soon) == arrival(on: top, along: -60, time: soon))
        let corner = try arrival(on: top, along: 201, time: SuccessWave.travelDuration - 0.01)
        #expect(isClose(corner.reveal, 1))
        // A place only gets more of the glow as time passes.
        var previous = 0.0
        for step in 0...30 {
            let reveal = try arrival(on: top, along: 120, time: 0.59 * Double(step) / 30).reveal
            #expect(reveal >= previous)
            previous = reveal
        }
        #expect(previous == 1)
    }

    @Test func testRunAlongAWallIsUneven() throws {
        let top = walls.top
        let time = top.impactTime + 0.06
        let frame = try #require(SuccessWave.frame(at: SuccessWave.delay + time, from: start, reach: sheetReach))
        func reveal(unevenness: Double) -> Double {
            SuccessWaveCollision.arrival(on: top, along: 110, time: time, radius: frame.radius,
                                         unevenness: unevenness, startRadius: start, reach: sheetReach).reveal
        }
        // The same place is reached sooner or later by its share of the unevenness.
        #expect(reveal(unevenness: -1) > reveal(unevenness: 0))
        #expect(reveal(unevenness: 0) > reveal(unevenness: 1))
        #expect(reveal(unevenness: 5) == reveal(unevenness: 1))
    }

    @Test func testWallFlashesWhereItIsHitAndNothingComesBack() throws {
        #expect(SuccessWaveCollision.flash(age: -0.01, along: 0) == 0)
        #expect(SuccessWaveCollision.flash(age: 0, along: 0) == 1)
        #expect(SuccessWaveCollision.flash(age: 0, along: 60) < 0.6)
        #expect(SuccessWaveCollision.flash(age: 0, along: 60) == SuccessWaveCollision.flash(age: 0, along: -60))
        #expect(SuccessWaveCollision.flash(age: 0.3, along: 0) < 0.12)
        // The nearest wall flashes hardest.
        let afterTop = try arrival(on: walls.top, along: 0, time: walls.top.impactTime + 0.02)
        let afterBottom = try arrival(on: walls.bottom, along: 0, time: walls.bottom.impactTime + 0.02)
        #expect(afterTop.flash > afterBottom.flash)
        #expect(afterTop.line > 0)
        let later = try arrival(on: walls.top, along: 0, time: walls.top.impactTime + 0.25)
        #expect(later.flash < afterTop.flash / 3)
        // No recoil: once a place is lit it is lit in full, neither deeper nor
        // stronger for having just been reached.
        #expect(later.reveal == 1)
        let strip = SuccessWaveLanding.Strip(depth: 1, strength: 0.5)
        let settled = SuccessWaveGlow.sample(strip: strip, arrival: .init(reveal: 1, flash: 0, line: 0),
                                             fullDepth: 100, along: 200, length: 400)
        let flashing = SuccessWaveGlow.sample(strip: strip, arrival: .init(reveal: 1, flash: 1, line: 1),
                                              fullDepth: 100, along: 200, length: 400)
        #expect(settled.depth == 100)
        #expect(flashing.depth == settled.depth)
        // The bright line is the flash's: none far from the point of impact.
        #expect(try arrival(on: walls.top, along: 190, time: SuccessWave.travelDuration - 0.01).line < 0.01)
    }

    // MARK: - the glow's bands

    @Test func testBandSharesAddUpAndStraddleTheDepth() {
        let depths = SuccessWaveGlow.bandDepths
        #expect(depths == depths.sorted())
        #expect(depths.count >= 5)
        for depth in stride(from: CGFloat(0), through: 400, by: 3.5) {
            let shares = SuccessWaveGlow.bandShares(forDepth: depth)
            #expect(shares.count == depths.count)
            #expect(isClose(shares.reduce(0, +), 1))
            #expect(shares.allSatisfy { $0 >= 0 && $0 <= 1 })
            #expect(shares.filter { $0 > 0 }.count <= 2)
            // Inside the bands' range the shares weigh out to the depth itself.
            if let first = depths.first, let last = depths.last, depth >= first, depth <= last {
                let weighed = zip(shares, depths).reduce(0.0) { $0 + $1.0 * Double($1.1) }
                #expect(isClose(weighed, Double(depth), tolerance: 1e-6))
            }
        }
        for (index, depth) in depths.enumerated() {
            #expect(SuccessWaveGlow.bandShares(forDepth: depth)[index] == 1)
        }
        #expect(SuccessWaveGlow.bandShares(forDepth: 1)[0] == 1)
        #expect(SuccessWaveGlow.bandShares(forDepth: 9000)[depths.count - 1] == 1)
    }

    @Test func testBandSharesChangeWithoutAStep() {
        // What makes the glow smooth: a small change of depth is a small change of every band.
        var previous = SuccessWaveGlow.bandShares(forDepth: 0)
        for depth in stride(from: CGFloat(0.5), through: 360, by: 0.5) {
            let shares = SuccessWaveGlow.bandShares(forDepth: depth)
            for (now, before) in zip(shares, previous) {
                #expect(abs(now - before) < 0.05)
            }
            previous = shares
        }
        #expect(SuccessWaveGlow.sampleSpacing <= 10)
        #expect(SuccessWaveGlow.falloff.first?.share == 1)
        #expect(SuccessWaveGlow.falloff.last?.share == 0)
        #expect(SuccessWaveGlow.falloff.map(\.share) == SuccessWaveGlow.falloff.map(\.share).sorted(by: >))
        #expect(SuccessWaveGlow.falloff.map(\.location) == SuccessWaveGlow.falloff.map(\.location).sorted())
    }

    @Test func testGlowIsThinnedTowardsTheCornersAndWholeBetweenThem() {
        #expect(SuccessWaveGlow.cornerSoftness(along: 0, length: 400) == SuccessWaveGlow.cornerShare)
        #expect(SuccessWaveGlow.cornerSoftness(along: 400, length: 400) == SuccessWaveGlow.cornerShare)
        #expect(SuccessWaveGlow.cornerSoftness(along: 200, length: 400) == 1)
        #expect(SuccessWaveGlow.cornerSoftness(along: SuccessWaveGlow.cornerDistance, length: 400) == 1)
        let near = SuccessWaveGlow.cornerSoftness(along: 20, length: 400)
        #expect(near > SuccessWaveGlow.cornerShare)
        #expect(near < 1)
        // Two edges meeting in a corner add up to about one edge's worth, not two.
        #expect(SuccessWaveGlow.cornerShare * 2 <= 1.2)
    }

    @Test func testGlowSampleFollowsTheLandingTheArrivalAndTheFlash() {
        let strip = SuccessWaveLanding.Strip(depth: 0.8, strength: 0.6)
        func sample(reveal: Double, flash: Double = 0, along: CGFloat = 200) -> SuccessWaveGlow.Sample {
            SuccessWaveGlow.sample(strip: strip, arrival: .init(reveal: reveal, flash: flash, line: flash),
                                   fullDepth: 150, along: along, length: 400)
        }
        #expect(sample(reveal: 0) == SuccessWaveGlow.Sample(depth: 0, body: 0, hot: 0, line: 0))
        let whole = sample(reveal: 1)
        #expect(isClose(Double(whole.depth), 120))
        #expect(isClose(whole.body, 0.6))
        #expect(isClose(whole.hot, 0.6 * SuccessWaveGlow.hotShare))
        #expect(whole.line == 0)
        // Arriving, it grows inwards from the wall and gains strength.
        let arriving = sample(reveal: 0.5)
        #expect(arriving.depth < whole.depth)
        #expect(arriving.depth > 0)
        #expect(arriving.body < whole.body)
        // The flash makes it brighter and hotter, never deeper, and draws the line.
        let flashing = sample(reveal: 1, flash: 1)
        #expect(flashing.body > whole.body)
        #expect(flashing.hot == 1)
        #expect(flashing.line == 1)
        #expect(flashing.depth == whole.depth)
        // At a corner there is less of it and no line.
        let corner = sample(reveal: 1, flash: 1, along: 0)
        #expect(corner.body < flashing.body)
        #expect(corner.line == 0)
    }

    @Test func testGlowsGreenVariesAlongTheOutlineAndIntoTheSheet() {
        var drifts: [Double] = []
        for step in 0...40 {
            let drift = SuccessWaveGlow.drift(along: Double(step) / 40, time: 0.4, phase: 0.9)
            #expect(drift >= 0 && drift <= 1)
            drifts.append(drift)
        }
        #expect((drifts.max() ?? 0) - (drifts.min() ?? 0) > 0.3)
        // Slow: neighbouring places are nearly the same colour.
        for (now, before) in zip(drifts.dropFirst(), drifts) {
            #expect(abs(now - before) < 0.08)
        }
        #expect(SuccessWaveGlow.drift(along: 0.3, time: 0.4, phase: 0.9) != SuccessWaveGlow.drift(along: 0.3, time: 0.9, phase: 0.9))
        for style in [SuccessWave.Style.dark, .light] {
            #expect(SuccessWaveGlow.bandTint(0, drift: 0, style: style) == style.glowBody)
            #expect(SuccessWaveGlow.bandTint(0, drift: 1, style: style) == style.glowDrift)
            // Deeper bands are a deeper green; the hot edge is the lightest and yellowest.
            let shallow = SuccessWaveGlow.bandTint(0, drift: 0.5, style: style)
            let deep = SuccessWaveGlow.bandTint(SuccessWaveGlow.bandDepths.count - 1, drift: 0.5, style: style)
            #expect(deep.green < shallow.green)
            #expect(deep.red <= shallow.red)
            #expect(style.glowHot.red > style.glowBody.red)
            #expect(style.glowHot.green > style.glowBody.green)
            #expect(style.glowHot != style.glowBody)
        }
        let half = SuccessWaveGlow.Tint(red: 0, green: 0, blue: 0)
            .mixed(with: .init(red: 1, green: 0.5, blue: 0.2), by: 0.5)
        #expect(half == SuccessWaveGlow.Tint(red: 0.5, green: 0.25, blue: 0.1))
        #expect(SuccessWave.Style.dark.glowBody.mixed(with: .init(red: 1, green: 1, blue: 1), by: 7)
                == SuccessWaveGlow.Tint(red: 1, green: 1, blue: 1))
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
