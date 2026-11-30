import SwiftUI

/// A CSS `cubic-bezier(x1, y1, x2, y2)` timing curve: progress as a function of
/// the fraction of time passed. Kept as numbers so the same curve can drive a
/// SwiftUI animation and be evaluated directly (the shine's position).
struct TimingCurve: Equatable {
    var x1: Double
    var y1: Double
    var x2: Double
    var y2: Double

    /// Upstream's `EASE_STANDARD` (`styles/motion.ts`): changes inside the sheet.
    static let standard = TimingCurve(x1: 0.4, y1: 0, x2: 0.2, y2: 1)
    /// CSS `ease-out`, the curve of both shines.
    static let easeOut = TimingCurve(x1: 0, y1: 0, x2: 0.58, y2: 1)

    func animation(duration: TimeInterval) -> Animation {
        .timingCurve(x1, y1, x2, y2, duration: duration)
    }

    /// Progress (0...1) once `fraction` (0...1) of the duration has passed.
    func progress(at fraction: Double) -> Double {
        if fraction <= 0 { return 0 }
        if fraction >= 1 { return 1 }
        // x(t) rises monotonically for control points inside 0...1, so bisection finds t.
        var low = 0.0
        var high = 1.0
        var t = fraction
        for _ in 0..<40 {
            let x = Self.bezier(t, x1, x2)
            if abs(x - fraction) < 1e-7 { break }
            if x < fraction { low = t } else { high = t }
            t = (low + high) / 2
        }
        return Self.bezier(t, y1, y2)
    }

    /// One coordinate of a cubic Bézier from 0 to 1 with control values `a` and `b`.
    private static func bezier(_ t: Double, _ a: Double, _ b: Double) -> Double {
        let u = 1 - t
        return 3 * u * u * t * a + 3 * u * t * t * b + t * t * t
    }
}

/// Timings of the wallet picker's motion, as upstream @tonconnect/ui 6.0.0 sets
/// them (`styles/motion.ts`, `components/crossfade`, `mobile-universal-modal`,
/// `components/wallet-status-icon`).
enum PickerMotion {
    /// The press scale of buttons and tiles (upstream `PRESS_TRANSITION`).
    static let pressDuration: TimeInterval = 0.2
    /// How long the sheet's content takes to settle into a new screen
    /// (upstream `RESIZE_DURATION`).
    static let resizeDuration: TimeInterval = 0.42
    /// A leaving screen fades out over this long (upstream `FADE_OUT_DURATION`)...
    static let fadeOutDuration: TimeInterval = 0.2
    /// ...and the new one starts fading in this much later, ending with the resize
    /// (upstream `FADE_IN_DELAY`).
    static let fadeInDelay: TimeInterval = 0.1
    /// The folded wallets row leaves faster than it comes in (upstream `fold`).
    static let foldDuration: TimeInterval = 0.26
    /// The icons on the "Other wallets" toggle fade faster than they fold away.
    static let toggleIconsFadeDuration: TimeInterval = 0.24
    /// How far above its place the wallets row starts and ends its fade.
    static let foldOffset: CGFloat = -12

    /// One lap of the waiting ring's lit segment, and the lap with Reduce Motion on.
    static let ringLapDuration: TimeInterval = 1.4
    static let ringLapDurationReducedMotion: TimeInterval = 4
    /// The lit part of the ring (upstream `stroke-dasharray: 24 76` of a path of 100).
    static let ringSegmentLength = 0.24

    static func ringLapDuration(reduceMotion: Bool) -> TimeInterval {
        reduceMotion ? ringLapDurationReducedMotion : ringLapDuration
    }

    /// The parts of the ring's outline, as fractions of its length, that the lit
    /// segment covers when it starts `phase` of the way round: one, or two when
    /// it crosses the outline's starting point.
    static func ringSegmentRanges(phase: Double, length: Double = ringSegmentLength) -> [ClosedRange<Double>] {
        let start = phase - phase.rounded(.down)
        let end = start + length
        return end <= 1 ? [start...end] : [start...1, 0...(end - 1)]
    }

    static var press: Animation { TimingCurve.standard.animation(duration: pressDuration) }
    static var resize: Animation { TimingCurve.standard.animation(duration: resizeDuration) }

    /// Screens change by a crossfade: the old one fades out where it was while
    /// the new one fades in a moment later. Opacity only, so it stays with
    /// Reduce Motion, as upstream's does.
    static var crossfade: AnyTransition {
        .asymmetric(
            insertion: .opacity.animation(
                TimingCurve.standard.animation(duration: resizeDuration - fadeInDelay).delay(fadeInDelay)),
            removal: .opacity.animation(TimingCurve.standard.animation(duration: fadeOutDuration)))
    }

    /// The wallets row under "Other wallets": it comes in from under the toggle
    /// as long as the resize takes and leaves faster.
    static var foldingRow: AnyTransition {
        let moved = AnyTransition.opacity.combined(with: .offset(y: foldOffset))
        return .asymmetric(
            insertion: moved.animation(resize),
            removal: moved.animation(TimingCurve.standard.animation(duration: foldDuration)))
    }
}

/// How far a control shrinks while pressed: upstream's touch values
/// (`connect-button/style.ts`, `wallet-item/style.ts`, `icon-button/style.ts`,
/// and `button/style.ts`, whose `m` step of 0.04 doubles on touch).
enum PressScale {
    static let fullWidthButton: CGFloat = 0.96
    static let walletTile: CGFloat = 0.92
    static let headerButton: CGFloat = 0.92
    static let smallButton: CGFloat = 0.92
    /// Upstream's "Other wallets" toggle is a plain button with no press transform.
    static let none: CGFloat = 1
}

/// When a shine crosses its control: `passes` crossings, each in the first
/// `passDuration` of a `cycle`, the first one `delay` after the control appears.
/// Then it stops for good (upstream: endless motion next to text distracts).
struct ShineSchedule: Equatable {
    var delay: TimeInterval
    var cycle: TimeInterval
    var passDuration: TimeInterval
    var passes: Int
    var curve = TimingCurve.easeOut

    /// The full-width connect buttons (upstream `shinyClass`).
    static let connectButton = ShineSchedule(delay: 0.6, cycle: 2, passDuration: 0.75, passes: 2)
    /// A wallet's icon in the lists (upstream `iconShine`).
    static let walletIcon = ShineSchedule(delay: 1.5, cycle: 3, passDuration: 0.75, passes: 2)

    /// The moment the last crossing ends; nothing moves after it.
    var end: TimeInterval { delay + cycle * Double(max(passes - 1, 0)) + passDuration }

    /// Where the band is `elapsed` seconds after the control appeared, in widths
    /// of the control: -1 is wholly off its leading edge, 1 wholly off its
    /// trailing edge. `nil` while no crossing is under way.
    func position(at elapsed: TimeInterval) -> Double? {
        guard passes > 0, cycle > 0, passDuration > 0 else { return nil }
        let sinceStart = elapsed - delay
        guard sinceStart >= 0 else { return nil }
        let pass = Int(sinceStart / cycle)
        guard pass < passes else { return nil }
        let intoPass = sinceStart - Double(pass) * cycle
        guard intoPass < passDuration else { return nil }
        return -1 + 2 * curve.progress(at: intoPass / passDuration)
    }
}

/// The light band of upstream's shines, laid over a control and crossing it on
/// a ``ShineSchedule``. Put it in an overlay clipped to the control's shape; it
/// takes no part in layout or hit testing. Absent with Reduce Motion.
struct ShineOverlay: View {
    var schedule: ShineSchedule
    /// Dims the band (upstream `--tc-shine-opacity`).
    var opacity: Double = 1

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var start: Date?
    @State private var isFinished = false

    var body: some View {
        if !reduceMotion && !isFinished {
            GeometryReader { proxy in
                TimelineView(.animation) { context in
                    let position = start.flatMap { schedule.position(at: context.date.timeIntervalSince($0)) }
                    Self.band
                        .frame(width: proxy.size.width, height: proxy.size.height)
                        .offset(x: (position ?? -1) * proxy.size.width)
                        .opacity(position == nil ? 0 : opacity)
                }
            }
            .allowsHitTesting(false)
            .accessibilityHidden(true)
            .task {
                start = Date()
                try? await Task.sleep(for: .seconds(schedule.end))
                if !Task.isCancelled { isFinished = true }
            }
        }
    }

    /// `linear-gradient(to right, transparent, rgba(232, 232, 232, 0.3), transparent)`.
    private static var band: LinearGradient {
        let light = Color(red: 232 / 255, green: 232 / 255, blue: 232 / 255)
        return LinearGradient(colors: [light.opacity(0), light.opacity(0.3), light.opacity(0)],
                              startPoint: .leading, endPoint: .trailing)
    }
}

/// Press feedback for every control of the picker: the label shrinks to `scale`
/// while pressed and comes back, over upstream's 0.2s curve. The label draws
/// its own background, so the whole control scales as one. Reduce Motion keeps
/// it, as upstream does; a disabled control does not react.
struct PressScaleButtonStyle: ButtonStyle {
    var scale: CGFloat

    func makeBody(configuration: Configuration) -> some View {
        PressedLabel(configuration: configuration, scale: scale)
    }

    private struct PressedLabel: View {
        let configuration: Configuration
        let scale: CGFloat
        @Environment(\.isEnabled) private var isEnabled

        var body: some View {
            configuration.label
                .contentShape(Rectangle())
                .opacity(isEnabled ? 1 : 0.5)
                .scaleEffect(configuration.isPressed && isEnabled ? scale : 1)
                .animation(PickerMotion.press, value: configuration.isPressed)
        }
    }
}

extension View {
    func tcPressScale(_ scale: CGFloat) -> some View {
        buttonStyle(PressScaleButtonStyle(scale: scale))
    }
}
