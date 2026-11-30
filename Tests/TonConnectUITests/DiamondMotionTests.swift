import Foundation
import Testing
@testable import TonConnectUI

/// How the 3D diamond moves, with upstream's numbers (`renderer.ts`,
/// `performance.ts`, 6.0.0). Nothing waits on a clock: the motion is stepped
/// by hand, a 60 Hz frame at a time.
struct DiamondMotionTests {

    private static let frame = 1.0 / 60

    /// A diamond whose model has drawn and whose opening spin is long over.
    private func settledMotion(pressScale: Double = 1.7) -> DiamondMotion {
        var motion = DiamondMotion(pressScale: pressScale)
        motion.advance(frameTime: Self.frame)
        motion.markFirstFrameDrawn()
        run(&motion, seconds: 20)
        return motion
    }

    private func run(_ motion: inout DiamondMotion, seconds: Double) {
        for _ in 0..<Int((seconds / Self.frame).rounded()) {
            motion.advance(frameTime: Self.frame)
        }
    }

    /// Degrees turned over `seconds`, whole turns included.
    private func turned(_ motion: inout DiamondMotion, seconds: Double) -> Double {
        var total = 0.0
        for _ in 0..<Int((seconds / Self.frame).rounded()) {
            let before = motion.yaw
            motion.advance(frameTime: Self.frame)
            var delta = motion.yaw - before
            if delta < -180 { delta += 360 }
            if delta > 180 { delta -= 360 }
            total += delta
        }
        return total
    }

    // MARK: - numbers

    @Test func testConstantsFollowUpstream() {
        #expect(DiamondMotion.stillFadeDuration == 0.2)
        #expect(DiamondMotion.turnDuration == 10.54)
        #expect(DiamondMotion.tapTurnDuration == 1.8)
        #expect(DiamondMotion.tapTurns == 3)
        #expect(DiamondMotion.maxTapDuration == 0.25)
        #expect(DiamondMotion.growSpringStiffness == 196)
        #expect(DiamondMotion.growSpringDampingRatio == 0.42)
        #expect(DiamondMotion.spinKick == 22)
        #expect(DiamondMotion.spinKickPush == 0.12)
        #expect(DiamondMotion.spinKickFriction == 0.65)
        #expect(DiamondMotion.touchSlop == 8)
        #expect(DiamondMotion.dragHalfTurnDistance == 220)
        #expect(DiamondMotion.pitchLimit == 63)
        #expect(DiamondMotion.maxDragVelocity == 286)
        #expect(DiamondMotion.flingMinSpeed == 600)
        #expect(DiamondMotion.flingSpeed == 1117)
        #expect(DiamondMotion.idleResumeDuration == 0.75)
    }

    @Test func testFrameTimeIsCappedAfterStall() {
        #expect(DiamondMotion.frameTime(now: 5, lastFrameTime: nil) == 1.0 / 60)
        #expect(abs(DiamondMotion.frameTime(now: 5.02, lastFrameTime: 5) - 0.02) < 1e-9)
        #expect(DiamondMotion.frameTime(now: 9, lastFrameTime: 5) == 0.1)
    }

    // MARK: - turning on its own

    @Test func testDiamondStaysPutUntilStillHasFaded() {
        var motion = DiamondMotion(pressScale: 1.7)
        run(&motion, seconds: 1)
        #expect(motion.yaw == 0)

        motion.markFirstFrameDrawn()
        run(&motion, seconds: 0.15)
        #expect(motion.yaw == 0)
        run(&motion, seconds: 0.2)
        #expect(motion.yaw > 0)
    }

    @Test func testOpeningKickPeaksAtTwentyTwoTimesIdleSpeed() {
        var motion = DiamondMotion(pressScale: 1.7)
        motion.advance(frameTime: Self.frame)
        #expect(motion.kickBoost == 1)
        motion.markFirstFrameDrawn()
        motion.advance(frameTime: DiamondMotion.stillFadeDuration)
        #expect(abs(motion.kickBoost - 1) < 1e-9)
        motion.advance(frameTime: DiamondMotion.spinKickPeakTime)
        #expect(abs(motion.kickBoost - 22) < 1e-6)
        run(&motion, seconds: 10)
        #expect(motion.kickBoost < 1.001)
    }

    @Test func testIdleTurnTakesTurnDuration() {
        var motion = settledMotion()
        let degrees = turned(&motion, seconds: 2)
        #expect(abs(degrees - 2 * 360 / 10.54) < 0.01)
        #expect(abs(motion.pitch) < 1e-6)
    }

    @Test func testShownAgainItGetsOpeningKickAgain() {
        var motion = settledMotion()
        #expect(motion.kickBoost < 1.001)
        motion.attach(pressScale: 1.7)
        motion.advance(frameTime: DiamondMotion.spinKickPeakTime)
        #expect(abs(motion.kickBoost - 22) < 1e-6)
    }

    // MARK: - press

    @Test func testPressSwellsToPressScaleAndNeverPastIt() {
        var motion = settledMotion(pressScale: 2.75)
        motion.touchDown(x: 100, y: 100, at: 0)
        #expect(motion.isGrown)
        var largest = 1.0
        var overshoot = 1.0
        for _ in 0..<120 {
            motion.advance(frameTime: Self.frame)
            largest = max(largest, motion.scale)
            overshoot = max(overshoot, motion.grow)
        }
        #expect(largest == 2.75)
        // The spring itself overshoots (damping ratio 0.42); the drawn scale is clamped.
        #expect(overshoot > 2.75)
        #expect(abs(motion.grow - 2.75) < 0.01)
    }

    @Test func testReleaseShrinksBackToRestingSize() {
        var motion = settledMotion()
        motion.touchDown(x: 100, y: 100, at: 0)
        run(&motion, seconds: 1)
        motion.touchUp(x: 100, y: 100, at: 1)
        run(&motion, seconds: 3)
        #expect(motion.scale == 1)
        #expect(!motion.isGrown)
    }

    // MARK: - tap

    @Test func testTapTurnsThreeTimesInTapTurnDuration() {
        var motion = settledMotion()
        let from = motion.yaw
        motion.touchDown(x: 100, y: 100, at: 10)
        motion.touchUp(x: 102, y: 101, at: 10.1)
        #expect(motion.isTurningOnTap)
        motion.advance(frameTime: 0.9)
        #expect(motion.isTurningOnTap)
        motion.advance(frameTime: 0.91)
        #expect(!motion.isTurningOnTap)
        #expect(abs(motion.yaw - from - 3 * 360) < 1e-6)
    }

    @Test func testTapTurnStartsFastAndEndsAtRest() {
        let turn = DiamondMotion.TapTurn(startTime: 0, fromYaw: 10, distance: 1080, tangent: 3 * 1080)
        #expect(turn.yaw(at: 0) == 10)
        #expect(abs(turn.yaw(at: 1) - 1090) < 1e-9)
        #expect(abs(turn.velocity(at: 0) - 3 * 1080 / 1.8) < 1e-9)
        #expect(abs(turn.velocity(at: 1)) < 1e-9)
    }

    @Test func testTapDuringTurnsKeepsItSpinning() {
        var motion = settledMotion()
        motion.touchDown(x: 100, y: 100, at: 10)
        motion.touchUp(x: 100, y: 100, at: 10.1)
        motion.advance(frameTime: 0.9)
        let before = motion.yaw
        motion.touchDown(x: 100, y: 100, at: 11)
        motion.touchUp(x: 100, y: 100, at: 11.1)
        #expect(motion.isTurningOnTap)
        motion.advance(frameTime: 1.81)
        #expect(abs(motion.yaw - before - 3 * 360) < 1e-6)
    }

    @Test func testLongPressIsNotTap() {
        var motion = settledMotion()
        motion.touchDown(x: 100, y: 100, at: 10)
        motion.touchUp(x: 100, y: 100, at: 10.3)
        #expect(!motion.isTurningOnTap)
    }

    @Test func testCancelledTouchIsNotTap() {
        var motion = settledMotion()
        motion.touchDown(x: 100, y: 100, at: 10)
        motion.touchUp(x: 100, y: 100, at: 10.1, cancelled: true)
        #expect(!motion.isTurningOnTap)
        #expect(!motion.isPressed)
    }

    // MARK: - drag

    @Test func testDragAcrossHalfTurnDistanceTurnsItHalfWay() {
        var motion = settledMotion()
        let from = motion.yaw
        motion.touchDown(x: 100, y: 300, at: 10)
        for step in 1...22 {
            motion.touchMove(x: 100 + Double(step) * 10, y: 300, at: 10 + Double(step) * 0.05)
        }
        #expect(abs(motion.targetYaw - from - 180) < 1e-9)
        // The drawn angle follows through a spring and catches up while held.
        let followed = turned(&motion, seconds: 2)
        #expect(abs(followed - 180) < 0.01)
    }

    @Test func testTiltMeetsGrowingResistanceAndNeverReachesLimit() {
        var motion = settledMotion()
        motion.touchDown(x: 100, y: 100, at: 10)
        motion.touchMove(x: 100, y: 177, at: 10.1)
        // 77 points ask for 63°; the resistance gives half of it.
        #expect(abs(motion.targetPitch - 31.5) < 1e-9)
        motion.touchMove(x: 100, y: 5000, at: 10.2)
        #expect(motion.targetPitch < 63)
        #expect(motion.targetPitch > 60)
        run(&motion, seconds: 2)
        #expect(motion.pitch < 63)
        #expect(motion.pitch > 60)
    }

    @Test func testLetGoItTipsBackLevel() {
        var motion = settledMotion()
        motion.touchDown(x: 100, y: 100, at: 10)
        motion.touchMove(x: 100, y: 300, at: 10.1)
        run(&motion, seconds: 1)
        #expect(motion.pitch > 40)
        motion.touchUp(x: 100, y: 300, at: 11.1)
        run(&motion, seconds: 2)
        #expect(abs(motion.pitch) < 0.01)
    }

    @Test func testLetGoWhileMovingItCarriesOnAtDragSpeed() {
        var motion = settledMotion()
        motion.touchDown(x: 100, y: 100, at: 10)
        // 100 points a second: about 82° a second, too slow for a flick.
        for step in 1...20 {
            motion.touchMove(x: 100 + Double(step) * 2, y: 100, at: 10 + Double(step) * 0.02)
        }
        motion.touchUp(x: 140, y: 100, at: 10.41)
        #expect(motion.spinVelocity == 0)
        #expect(abs(motion.yawVelocity - 100 * DiamondMotion.dragSpeed) < 1e-6)
    }

    @Test func testDragSpeedCarriedOnIsCapped() {
        var motion = settledMotion()
        motion.touchDown(x: 100, y: 100, at: 10)
        motion.touchMove(x: 110, y: 100, at: 10.2)
        motion.touchMove(x: 160, y: 100, at: 10.3)
        #expect(motion.yawVelocity == 286)
    }

    @Test func testHeldStillBeforeLettingGoItKeepsNoSpeed() {
        var motion = settledMotion()
        motion.touchDown(x: 100, y: 100, at: 10)
        motion.touchMove(x: 200, y: 100, at: 10.1)
        motion.touchUp(x: 200, y: 100, at: 10.5)
        #expect(motion.yawVelocity == 0)
        #expect(motion.spinVelocity == 0)
    }

    @Test func testFlickSetsItSpinningTheWayOfTheFlick() {
        var right = settledMotion()
        right.touchDown(x: 100, y: 100, at: 10)
        right.touchMove(x: 130, y: 100, at: 10.02)
        right.touchMove(x: 160, y: 100, at: 10.04)
        right.touchUp(x: 190, y: 100, at: 10.06)
        #expect(right.spinVelocity == 1117)
        #expect(right.yawVelocity == 0)

        var left = settledMotion()
        left.touchDown(x: 300, y: 100, at: 10)
        left.touchMove(x: 270, y: 100, at: 10.02)
        left.touchMove(x: 240, y: 100, at: 10.04)
        left.touchUp(x: 210, y: 100, at: 10.06)
        #expect(left.spinVelocity == -1117)
    }

    @Test func testFlickSpinsAboutTwoTurnsThenSlowsToItsOwnPace() {
        var motion = settledMotion()
        motion.touchDown(x: 100, y: 100, at: 10)
        motion.touchMove(x: 130, y: 100, at: 10.02)
        motion.touchMove(x: 160, y: 100, at: 10.04)
        motion.touchUp(x: 190, y: 100, at: 10.06)
        let spun = turned(&motion, seconds: 8)
        // The flick's own share is 1117 × 0.7 = 782°, on top of eight seconds of idle turning.
        let idle = 8 * DiamondMotion.idleSpeed
        #expect(spun > 782 + idle - 30 && spun < 782 + idle + 30)
        #expect(motion.spinVelocity == 0)
    }

    @Test func testInteractionLostLetsGoWithoutTurn() {
        var motion = settledMotion()
        motion.touchDown(x: 100, y: 100, at: 10)
        motion.interactionLost()
        #expect(!motion.isPressed)
        #expect(!motion.isTurningOnTap)
        motion.touchUp(x: 100, y: 100, at: 10.1)
        #expect(!motion.isTurningOnTap)
    }

    // MARK: - frame watchdog

    @Test func testWatchdogAcceptsSixtyFramesPerSecond() {
        var watchdog = DiamondFrameWatchdog()
        var now = 0.0
        while now < 10 {
            #expect(watchdog.track(now: now) == nil)
            now += 1.0 / 60
        }
    }

    @Test func testWatchdogReportsMedianIntervalBelowTwentyFramesPerSecond() {
        var watchdog = DiamondFrameWatchdog()
        var reported: Double?
        var now = 0.0
        while now < 4, reported == nil {
            reported = watchdog.track(now: now)
            now += 0.07
        }
        #expect(reported.map { abs($0 - 0.07) < 1e-9 } == true)
        // Not within the warm-up second and the two-second window after it.
        #expect(now > 3)
    }

    @Test func testWatchdogStartsOverAfterPause() {
        var watchdog = DiamondFrameWatchdog()
        var now = 0.0
        for _ in 0..<40 {
            #expect(watchdog.track(now: now) == nil)
            now += 0.07
        }
        // A gap longer than a second is a pause, not a slow frame.
        now += 5
        for _ in 0..<40 {
            #expect(watchdog.track(now: now) == nil)
            now += 0.07
        }
    }
}
