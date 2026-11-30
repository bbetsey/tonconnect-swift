import SwiftUI

/// How an operation ended, as the operation sheet shows it. Every outcome
/// starts the same way, with the inhale of ``SuccessMorph``: the pending texts
/// are drawn into the icon, the icon is squeezed, the dots gather into their
/// halo and the icon's shape rounds off into a circle. They differ in what
/// follows. The wave is the reward and belongs to the success alone.
///
/// - `declined`: calm, not an error. A grey circle with a cross; the dots are
///   not thrown out but fall and fade, and the ring opens and dissolves.
/// - `walletError`: a clear signal. A red circle with an exclamation mark, a
///   short red pulse that dies well before the sheet's edges, and one damped
///   sideways shake of the badge.
/// - `networkProblem`: recoverable. An orange circle with a no-connection
///   glyph in a ring broken into dashes; a retry plays the change backwards
///   into the pending screen.
enum OperationOutcome: Hashable {
    case success, declined, walletError, networkProblem
}

/// The numbers of the unsuccessful outcomes. Times count from the moment the
/// outcome arrives, as ``SuccessMorph``'s do.
enum OutcomeMotion {
    /// The exhale of every outcome starts where the success's wave would.
    static var exhaleStart: TimeInterval { SuccessMorph.waveDelay }

    // MARK: the wallet error's shake

    /// The badge shudders sideways once: this far at most, this many times
    /// across and back, dying away over this long.
    static let shakeAmplitude: CGFloat = 10
    static let shakeOscillations = 3.0
    static let shakeDuration: TimeInterval = 0.5
    /// How fast the swings die away.
    static let shakeDamping = 3.0

    /// The badge's sideways offset `progress` (0...1) of the way through the
    /// shake: a sine that dies away and is at rest at both ends.
    static func shakeOffset(progress: Double) -> CGFloat {
        guard progress > 0, progress < 1 else { return 0 }
        let decay = exp(-shakeDamping * progress) * (1 - progress)
        let swing = sin(2 * .pi * shakeOscillations * progress)
        return shakeAmplitude * CGFloat(decay * swing)
    }

    // MARK: the wallet error's pulse

    /// The pulse leaves the badge's ring and is gone in this long...
    static let pulseDuration: TimeInterval = 0.45
    /// ...having gone this share of the sheet's width from the badge's centre.
    static let pulseReachShare: CGFloat = 1.0 / 3.0
    /// The soft part of the pulse's rim, on each side of its line.
    static let pulseRimHalfWidth: CGFloat = 10
    static let pulseLineWidth: CGFloat = 2

    struct Pulse: Equatable {
        var radius: CGFloat
        /// 0...1.
        var opacity: Double
    }

    /// The farthest the pulse goes from the badge's centre.
    static func pulseLimit(from startRadius: CGFloat, sheetWidth: CGFloat) -> CGFloat {
        max(sheetWidth * pulseReachShare, startRadius)
    }

    /// The pulse `elapsed` seconds after the outcome; `nil` before it leaves
    /// and after it has died.
    static func pulse(at elapsed: TimeInterval, from startRadius: CGFloat, sheetWidth: CGFloat) -> Pulse? {
        let since = elapsed - exhaleStart
        guard since >= 0, since < pulseDuration else { return nil }
        let fraction = since / pulseDuration
        let progress = CGFloat(TimingCurve.easeOut.progress(at: fraction))
        let limit = pulseLimit(from: startRadius, sheetWidth: sheetWidth)
        let left = 1 - fraction
        return Pulse(radius: startRadius + (limit - startRadius) * progress, opacity: left * left)
    }

    // MARK: the badge's size after the inhale

    /// Declined: the squeeze is simply let go, slowly and with no push.
    static var release: Animation { .spring(response: 0.55, dampingFraction: 1) }
    /// An error or a lost connection: back to its size at once, with no push.
    static var settle: Animation { .spring(response: 0.3, dampingFraction: 0.85) }
}

/// What the dots do after gathering, for the outcomes that are not a success.
/// As with ``SuccessDots``, a dot's place and brightness are a pure function
/// of time.
enum OutcomeDots {
    /// Declined: the dots fall this far over this long, spreading a little.
    static let fallDuration: TimeInterval = 0.85
    static let fallDistance: ClosedRange<CGFloat> = 50...170
    static let fallSpread: CGFloat = 16
    /// Wallet error: thrown out only this share of a success's throw, and gone at once.
    static let weakScatterDuration: TimeInterval = 0.32
    static let weakScatterShare: CGFloat = 0.12
    /// Network problem: they drift back out this share of the way they came, and fade.
    static let driftDuration: TimeInterval = 0.4
    static let driftShare: CGFloat = 0.2

    /// How long the dots take after gathering.
    static func exhaleDuration(for outcome: OperationOutcome) -> TimeInterval {
        switch outcome {
        case .success: return SuccessDots.end - SuccessDots.scatterStart
        case .declined: return fallDuration
        case .walletError: return weakScatterDuration
        case .networkProblem: return driftDuration
        }
    }

    /// The moment the last dot is gone.
    static func end(for outcome: OperationOutcome) -> TimeInterval {
        OutcomeMotion.exhaleStart + exhaleDuration(for: outcome)
    }

    /// A dot's own share, 0...1, of a range: how far it was to be thrown in a
    /// success, reused so that every dot behaves a little differently.
    static func variety(of dot: SuccessDots.Dot) -> CGFloat {
        let range = SuccessDots.flingDistance
        return (dot.flingDistance - range.lowerBound) / (range.upperBound - range.lowerBound)
    }

    /// The dot `elapsed` seconds after the outcome. Until the exhale it
    /// gathers exactly as for a success; `nil` before the dots appear and
    /// after they are gone.
    static func placement(of dot: SuccessDots.Dot, at elapsed: TimeInterval,
                          outcome: OperationOutcome) -> SuccessDots.Placement? {
        guard outcome != .success, elapsed >= OutcomeMotion.exhaleStart else {
            return SuccessDots.placement(of: dot, at: elapsed)
        }
        let duration = exhaleDuration(for: outcome)
        let since = elapsed - OutcomeMotion.exhaleStart
        guard since < duration else { return nil }
        let fraction = since / duration
        let left = 1 - fraction
        let haloX = dot.haloRadius * CGFloat(cos(dot.angle))
        let haloY = dot.haloRadius * CGFloat(sin(dot.angle))
        switch outcome {
        case .declined:
            // Gravity: the fall quickens. Each dot falls its own distance.
            let distance = fallDistance.lowerBound
                + (fallDistance.upperBound - fallDistance.lowerBound) * variety(of: dot)
            let fallen = distance * CGFloat(fraction * fraction)
            let sideways = fallSpread * CGFloat(dot.drift / SuccessDots.drift.upperBound) * CGFloat(fraction)
            // They stay visible while they fall and go out towards the end.
            return SuccessDots.Placement(offset: CGSize(width: haloX + sideways, height: haloY + fallen),
                                         opacity: dot.brightness * (1 - fraction * fraction))
        case .walletError:
            let thrown = dot.flingDistance * weakScatterShare * CGFloat(1 - left * left)
            let scale = (dot.haloRadius + thrown) / dot.haloRadius
            return SuccessDots.Placement(offset: CGSize(width: haloX * scale, height: haloY * scale),
                                         opacity: dot.brightness * left * left)
        case .networkProblem, .success:
            let drifted = dot.gatherDistance * driftShare * CGFloat(fraction)
            let scale = (dot.haloRadius + drifted) / dot.haloRadius
            return SuccessDots.Placement(offset: CGSize(width: haloX * scale, height: haloY * scale),
                                         opacity: dot.brightness * left)
        }
    }
}

/// The badge's sideways shudder on a wallet error, driven by one animated
/// number so that the offset follows ``OutcomeMotion/shakeOffset(progress:)``.
struct ShakeEffect: GeometryEffect {
    var progress: CGFloat

    var animatableData: CGFloat {
        get { progress }
        set { progress = newValue }
    }

    func effectValue(size: CGSize) -> ProjectionTransform {
        let offset = OutcomeMotion.shakeOffset(progress: Double(progress))
        return ProjectionTransform(CGAffineTransform(translationX: offset, y: 0))
    }
}

/// What is drawn over the sheet for an outcome that is not a success: the
/// dots gathering and then falling, scattering weakly or drifting away, and
/// the wallet error's pulse. No wave and no glow on the outline. Small discs,
/// one gradient fill and one stroke in a `Canvas`; it takes no part in layout
/// or hit testing and removes itself when done. The sheet does not show it
/// with Reduce Motion.
struct OutcomeEffectsView: View {
    var outcome: OperationOutcome
    /// The badge's centre, in this view's coordinates.
    var center: CGPoint
    /// Where the icon stood while pending: the dots gather round it as it travels.
    var waitingCenter: CGPoint
    /// The radius of the ring round the badge.
    var startRadius: CGFloat

    @Environment(\.colorScheme) private var colorScheme
    @State private var start = Date()
    @State private var isFinished = false

    /// The dots are white on a dark sheet and dark grey on a light one: these
    /// outcomes are not green.
    static let lightSheetDotWhiteness = 0.28
    static let dotOpacity = 0.9
    static let pulseOpacity = 0.85

    private var end: TimeInterval {
        max(OutcomeDots.end(for: outcome), OutcomeMotion.exhaleStart + OutcomeMotion.pulseDuration)
    }

    var body: some View {
        if !isFinished {
            TimelineView(.animation) { context in
                let elapsed = context.date.timeIntervalSince(start)
                let isDark = colorScheme == .dark
                Canvas { context, size in
                    if isDark { context.blendMode = .plusLighter }
                    if outcome == .walletError,
                       let pulse = OutcomeMotion.pulse(at: elapsed, from: startRadius, sheetWidth: size.width) {
                        Self.draw(pulse, center: center, in: context)
                    }
                    let dotsCenter = SuccessDots.center(at: elapsed, from: waitingCenter, to: center)
                    let color = isDark ? Color.white : Color(white: Self.lightSheetDotWhiteness)
                    Self.drawDots(at: elapsed, outcome: outcome, color: color, center: dotsCenter, in: context)
                }
            }
            .allowsHitTesting(false)
            .accessibilityHidden(true)
            .task {
                try? await Task.sleep(for: .seconds(end))
                if !Task.isCancelled { isFinished = true }
            }
        }
    }

    private static func draw(_ pulse: OutcomeMotion.Pulse, center: CGPoint, in context: GraphicsContext) {
        let red = Color(.systemRed)
        let strength = pulse.opacity * pulseOpacity
        let outer = pulse.radius + OutcomeMotion.pulseRimHalfWidth
        let inner = max(pulse.radius - OutcomeMotion.pulseRimHalfWidth, 0)
        let rim = Gradient(stops: [
            .init(color: red.opacity(0), location: 0),
            .init(color: red.opacity(strength * 0.7), location: 0.5),
            .init(color: red.opacity(0), location: 1),
        ])
        let outerRect = CGRect(x: center.x - outer, y: center.y - outer, width: outer * 2, height: outer * 2)
        context.fill(Path(ellipseIn: outerRect),
                     with: .radialGradient(rim, center: center, startRadius: inner, endRadius: outer))
        let lineRect = CGRect(x: center.x - pulse.radius, y: center.y - pulse.radius,
                              width: pulse.radius * 2, height: pulse.radius * 2)
        context.stroke(Path(ellipseIn: lineRect), with: .color(red.opacity(strength)),
                       lineWidth: OutcomeMotion.pulseLineWidth)
    }

    private static func drawDots(at elapsed: TimeInterval, outcome: OperationOutcome, color: Color,
                                 center: CGPoint, in context: GraphicsContext) {
        guard elapsed >= SuccessDots.gatherStart, elapsed < OutcomeDots.end(for: outcome) else { return }
        for dot in SuccessDots.dots {
            guard let placement = OutcomeDots.placement(of: dot, at: elapsed, outcome: outcome),
                  placement.opacity > 0.01 else { continue }
            let rect = CGRect(x: center.x + placement.offset.width - dot.diameter / 2,
                              y: center.y + placement.offset.height - dot.diameter / 2,
                              width: dot.diameter, height: dot.diameter)
            context.fill(Path(ellipseIn: rect), with: .color(color.opacity(placement.opacity * dotOpacity)))
        }
    }
}
