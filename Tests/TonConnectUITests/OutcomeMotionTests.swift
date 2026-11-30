import Foundation
import SwiftUI
import Testing
@testable import TonConnectUI

/// What the operation sheet's unsuccessful outcomes do after the shared
/// inhale: the wallet error's shake and pulse, and where the dots go. All of
/// it is a function of time, asked about chosen moments.
struct OutcomeMotionTests {

    private func isClose(_ value: Double, _ expected: Double, tolerance: Double = 1e-6) -> Bool {
        abs(value - expected) < tolerance
    }

    private func distance(_ placement: SuccessDots.Placement) -> Double {
        let x = Double(placement.offset.width)
        let y = Double(placement.offset.height)
        return (x * x + y * y).squareRoot()
    }

    private let start = OutcomeMotion.exhaleStart
    private let failures: [OperationOutcome] = [.declined, .walletError, .networkProblem]

    // MARK: - the shake

    @Test func testShakeIsAtRestAtBothEndsAndOutside() {
        #expect(OutcomeMotion.shakeOffset(progress: 0) == 0)
        #expect(OutcomeMotion.shakeOffset(progress: 1) == 0)
        #expect(OutcomeMotion.shakeOffset(progress: -0.5) == 0)
        #expect(OutcomeMotion.shakeOffset(progress: 2) == 0)
    }

    @Test func testShakeSwingsThreeTimesEachWayAndDiesAway() {
        // Sampled finely: count the turns from one side to the other.
        var crossings = 0
        var previous = 0.0
        var peaks: [Double] = []
        var peak = 0.0
        for step in 1..<600 {
            let offset = Double(OutcomeMotion.shakeOffset(progress: Double(step) / 600))
            if previous != 0, offset != 0, (previous < 0) != (offset < 0) {
                crossings += 1
                peaks.append(peak)
                peak = 0
            }
            peak = max(peak, abs(offset))
            previous = offset
        }
        peaks.append(peak)
        // Three whole oscillations: six half-swings, five changes of side.
        #expect(crossings == 5)
        #expect(peaks.count == 6)
        for index in 1..<peaks.count {
            #expect(peaks[index] < peaks[index - 1])
        }
        #expect(peaks[0] <= Double(OutcomeMotion.shakeAmplitude))
        #expect(peaks[0] > Double(OutcomeMotion.shakeAmplitude) * 0.5)
        #expect(OutcomeMotion.shakeOscillations == 3)
    }

    // MARK: - the pulse

    @Test func testPulseLeavesTheRingAndDiesAThirdOfTheSheetAway() throws {
        let ring = SuccessWave.startRadius
        let width: CGFloat = 402
        #expect(OutcomeMotion.pulse(at: start - 0.001, from: ring, sheetWidth: width) == nil)
        let leaving = try #require(OutcomeMotion.pulse(at: start, from: ring, sheetWidth: width))
        #expect(leaving == OutcomeMotion.Pulse(radius: ring, opacity: 1))
        var previous = leaving
        for step in 1..<20 {
            let elapsed = start + OutcomeMotion.pulseDuration * Double(step) / 20
            let pulse = try #require(OutcomeMotion.pulse(at: elapsed, from: ring, sheetWidth: width))
            #expect(pulse.radius >= previous.radius)
            #expect(pulse.opacity < previous.opacity)
            previous = pulse
        }
        let limit = OutcomeMotion.pulseLimit(from: ring, sheetWidth: width)
        #expect(isClose(Double(limit), 134))
        #expect(previous.radius <= limit)
        #expect(previous.opacity < 0.01)
        // It never comes near the sheet's edges: the badge is in the middle, 201pt from each side.
        #expect(limit + OutcomeMotion.pulseRimHalfWidth < width / 2 - 40)
        #expect(OutcomeMotion.pulse(at: start + OutcomeMotion.pulseDuration, from: ring, sheetWidth: width) == nil)
    }

    @Test func testPulseOnANarrowSheetStaysOnTheRing() throws {
        let ring = SuccessWave.startRadius
        let pulse = try #require(OutcomeMotion.pulse(at: start + 0.2, from: ring, sheetWidth: 30))
        #expect(pulse.radius == ring)
    }

    // MARK: - the dots

    @Test func testDotsGatherForEveryOutcomeAsForASuccess() {
        let moments = [SuccessDots.gatherStart, 0.1, 0.2, start - 0.001]
        for outcome in failures {
            for dot in SuccessDots.dots.prefix(40) {
                for moment in moments {
                    #expect(OutcomeDots.placement(of: dot, at: moment, outcome: outcome)
                            == SuccessDots.placement(of: dot, at: moment))
                }
            }
        }
    }

    @Test func testSuccessKeepsItsOwnScatter() {
        for dot in SuccessDots.dots.prefix(40) {
            #expect(OutcomeDots.placement(of: dot, at: 0.8, outcome: .success)
                    == SuccessDots.placement(of: dot, at: 0.8))
        }
        #expect(OutcomeDots.end(for: .success) == SuccessDots.end)
    }

    @Test func testDotsAreGoneWhenTheirExhaleEnds() throws {
        let dot = try #require(SuccessDots.dots.first)
        for outcome in failures {
            let end = OutcomeDots.end(for: outcome)
            // A moment past the end: the sum itself is not exact in binary.
            #expect(OutcomeDots.placement(of: dot, at: end + 0.0001, outcome: outcome) == nil)
            let last = try #require(OutcomeDots.placement(of: dot, at: end - 0.0001, outcome: outcome))
            #expect(last.opacity < 0.01)
            // Every one of them is over well before a success's dots would be.
            #expect(end < SuccessDots.end)
        }
    }

    @Test func testDeclinedDotsFallQuickeningAndDoNotScatter() throws {
        let span = OutcomeDots.fallDuration
        for dot in SuccessDots.dots {
            let halo = try #require(OutcomeDots.placement(of: dot, at: start, outcome: .declined))
            let early = try #require(OutcomeDots.placement(of: dot, at: start + span * 0.25, outcome: .declined))
            let middle = try #require(OutcomeDots.placement(of: dot, at: start + span * 0.5, outcome: .declined))
            let late = try #require(OutcomeDots.placement(of: dot, at: start + span * 0.75, outcome: .declined))
            #expect(isClose(distance(halo), Double(dot.haloRadius), tolerance: 0.01))
            // Down the screen, and faster as it goes.
            #expect(early.offset.height > halo.offset.height)
            #expect(middle.offset.height > early.offset.height)
            #expect(late.offset.height - middle.offset.height > middle.offset.height - early.offset.height)
            // Sideways only a little.
            #expect(abs(late.offset.width - halo.offset.width) <= OutcomeDots.fallSpread)
            #expect(late.opacity < middle.opacity)
            #expect(middle.opacity < early.opacity)
            let fallen = late.offset.height - halo.offset.height
            #expect(fallen <= OutcomeDots.fallDistance.upperBound)
        }
    }

    @Test func testWalletErrorDotsScatterOnlyALittle() throws {
        for dot in SuccessDots.dots {
            let last = try #require(OutcomeDots.placement(
                of: dot, at: OutcomeDots.end(for: .walletError) - 0.0001, outcome: .walletError))
            let thrown = distance(last) - Double(dot.haloRadius)
            #expect(thrown > 0)
            #expect(thrown <= Double(dot.flingDistance * OutcomeDots.weakScatterShare) + 0.01)
            let middle = try #require(OutcomeDots.placement(
                of: dot, at: start + OutcomeDots.weakScatterDuration / 2, outcome: .walletError))
            #expect(middle.opacity < dot.brightness * 0.5)
        }
        #expect(OutcomeDots.weakScatterShare < 0.2)
        #expect(OutcomeDots.weakScatterDuration < SuccessDots.end - SuccessDots.scatterStart)
    }

    @Test func testNetworkProblemDotsDriftBackOutAndFade() throws {
        for dot in SuccessDots.dots {
            let middle = try #require(OutcomeDots.placement(
                of: dot, at: start + OutcomeDots.driftDuration / 2, outcome: .networkProblem))
            let drifted = distance(middle) - Double(dot.haloRadius)
            #expect(drifted > 0)
            #expect(drifted <= Double(dot.gatherDistance * OutcomeDots.driftShare))
            #expect(isClose(middle.opacity, dot.brightness / 2, tolerance: 1e-6))
        }
    }

    // MARK: - the broken ring

    @Test func testBrokenRingWithNoGapCoversTheWholeOutline() {
        let ranges = BrokenRing<Circle>.dashRanges(count: 14, gap: 0)
        #expect(ranges.count == 14)
        #expect(ranges.first?.lowerBound == 0)
        #expect(isClose(Double(ranges.last?.upperBound ?? 0), 1))
        for index in 1..<ranges.count {
            #expect(isClose(Double(ranges[index].lowerBound), Double(ranges[index - 1].upperBound)))
        }
    }

    @Test func testBrokenRingLeavesItsGapBetweenDashes() {
        let gap = WalletStatusIconMetrics.brokenRingGap
        let count = WalletStatusIconMetrics.brokenRingDashes
        let ranges = BrokenRing<Circle>.dashRanges(count: count, gap: gap)
        let covered = ranges.reduce(0.0) { $0 + Double($1.upperBound - $1.lowerBound) }
        #expect(isClose(covered, 1 - Double(gap)))
        for index in 1..<ranges.count {
            let space = Double(ranges[index].lowerBound - ranges[index - 1].upperBound)
            #expect(isClose(space, Double(gap) / Double(count)))
        }
        #expect(BrokenRing<Circle>.dashRanges(count: 0, gap: gap).isEmpty)
    }

    // MARK: - the statuses

    @Test func testOnlyTheOperationSheetsStatesAreResults() {
        #expect(!WalletStatusIconStatus.waiting.isResult)
        #expect(!WalletStatusIconStatus.error.isResult)
        for status in [WalletStatusIconStatus.success, .declined, .walletError, .networkProblem] {
            #expect(status.isResult)
        }
    }
}
