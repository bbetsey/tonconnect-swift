import SwiftUI

/// The numbers of the success wave on the operation sheet: a ring that leaves
/// the ring round the success badge, crosses the sheet and lands on its outline
/// as a glow. Our own effect, not upstream's. Everything here is a pure
/// function of elapsed time and the sheet's geometry; ``SuccessWaveView`` only
/// draws it. Times count from the moment the operation succeeds.
enum SuccessWave {
    /// The wave leaves once the icon has arrived at the badge's place
    /// (``SuccessMorph/waveDelay``).
    static var delay: TimeInterval { SuccessMorph.waveDelay }
    /// The ring goes from the badge to just past the sheet's farthest corner in this long.
    static let travelDuration: TimeInterval = 0.6
    /// The glow on the outline fades this long after the ring has left.
    static let glowFadeDuration: TimeInterval = 0.4
    /// The ring and its haze start fading this far into the travel and are
    /// gone when it ends: the outline's glow takes over from them.
    static let waveFadeStart = 0.5
    /// How the ring's radius grows: fast off the badge, slowing towards the edges.
    static let travelCurve = TimingCurve.easeOut

    /// Where the wave starts: on the ring round the badge. A round ring is
    /// its own circle. A rounded-square one is not a circle, so the wave
    /// starts halfway between the ring's sides and its corners, within 3pt of
    /// the ring everywhere and under the rim's soft band.
    static func startRadius(roundRing: Bool) -> CGFloat {
        let halfSide = WalletStatusIconMetrics.ringSize / 2
        guard !roundRing else { return halfSide }
        let cornerRadius = WalletStatusIconMetrics.ringRadius(round: false)
        let diagonal: CGFloat = 2
        let toCorner = (halfSide - cornerRadius) * diagonal.squareRoot() + cornerRadius
        return (halfSide + toCorner) / 2
    }

    /// The soft part of the rim, on each side of its bright line.
    static let rimHalfWidth: CGFloat = 14
    /// The bright line in the middle of the rim.
    static let rimCoreWidth: CGFloat = 2
    /// How far behind the rim its haze trails.
    static let hazeWidth: CGFloat = 150
    /// How far into the sheet the outline's glow reaches from the top and the sides.
    static let glowWidth: CGFloat = 36
    /// How far it reaches from the bottom edge, where it is strongest.
    static let glowBottomHeight: CGFloat = 96
    /// The glow appears over this distance behind the rim.
    static let glowRevealFeather: CGFloat = 48
    /// The glow on the top and the sides, as a share of the glow at the bottom.
    static let glowOutlineShare = 0.6

    /// The moment nothing is drawn any more.
    static var duration: TimeInterval { delay + travelDuration + glowFadeDuration }

    /// One moment of the effect.
    struct Frame: Equatable {
        /// The radius of the rim's bright line.
        var radius: CGFloat
        /// The strength of the ring and its haze, 0...1.
        var waveOpacity: Double
        /// The strength of the glow on the outline, 0...1. The glow shows only
        /// where the ring has already passed.
        var glowOpacity: Double
    }

    /// The distance from `center` to the farthest corner of a sheet of `size`:
    /// the radius at which the ring has covered the whole sheet.
    static func reachRadius(from center: CGPoint, in size: CGSize) -> CGFloat {
        let horizontal = max(center.x, size.width - center.x)
        let vertical = max(center.y, size.height - center.y)
        return (horizontal * horizontal + vertical * vertical).squareRoot()
    }

    /// The effect `elapsed` seconds after the success, for a ring that leaves
    /// at `startRadius` and has to grow to `reach`. `nil` before the wave
    /// starts and after the glow has faded.
    static func frame(at elapsed: TimeInterval, from startRadius: CGFloat, reach: CGFloat) -> Frame? {
        let sinceStart = elapsed - delay
        guard sinceStart >= 0, elapsed < duration else { return nil }
        // Past the corner by the feather, so the whole outline ends up lit.
        let end = max(reach, startRadius) + glowRevealFeather
        if sinceStart < travelDuration {
            let fraction = sinceStart / travelDuration
            let progress = CGFloat(travelCurve.progress(at: fraction))
            let radius = startRadius + (end - startRadius) * progress
            return Frame(radius: radius, waveOpacity: waveOpacity(travelFraction: fraction), glowOpacity: 1)
        }
        let fadeFraction = (sinceStart - travelDuration) / glowFadeDuration
        return Frame(radius: end, waveOpacity: 0, glowOpacity: 1 - fadeFraction)
    }

    /// Full strength until ``waveFadeStart`` of the travel, then down to nothing.
    private static func waveOpacity(travelFraction: Double) -> Double {
        guard travelFraction > waveFadeStart else { return 1 }
        let fading = (travelFraction - waveFadeStart) / (1 - waveFadeStart)
        return max(1 - fading, 0)
    }

    /// How strongly the wave is drawn in one colour scheme. Light added onto a
    /// dark sheet reads as a glow; on a light sheet adding light only washes
    /// out, so there the green is laid over the sheet at higher strengths.
    struct Style: Equatable {
        /// Whether the green is added to what is under it or laid over it.
        var isAdditive: Bool
        var hazeOpacity: Double
        var rimOpacity: Double
        /// How far the rim's bright line is pushed towards white, 0...1.
        var coreWhiteness: Double
        var coreOpacity: Double
        var glowOpacity: Double

        static let dark = Style(isAdditive: true, hazeOpacity: 0.5, rimOpacity: 0.85,
                                coreWhiteness: 0.55, coreOpacity: 0.9, glowOpacity: 0.9)
        static let light = Style(isAdditive: false, hazeOpacity: 0.55, rimOpacity: 0.9,
                                 coreWhiteness: 0, coreOpacity: 1, glowOpacity: 0.95)

        static func style(for colorScheme: ColorScheme) -> Style {
            colorScheme == .dark ? .dark : .light
        }
    }
}

/// Where the wave starts: the badge's centre and the radius of the ring round it.
struct SuccessWaveOrigin {
    var center: Anchor<CGPoint>
    var startRadius: CGFloat
}

/// Reports where the success badge is, so the sheet can start the wave on it.
struct SuccessWaveOriginKey: PreferenceKey {
    static let defaultValue: SuccessWaveOrigin? = nil

    static func reduce(value: inout SuccessWaveOrigin?, nextValue: () -> SuccessWaveOrigin?) {
        value = value ?? nextValue()
    }
}

/// The success wave, drawn once over the whole sheet: gradient fills and one
/// stroke in a `Canvas`, with no blur pass and no shader. It takes no part in
/// layout or hit testing and removes itself when done. The sheet does not show
/// it with Reduce Motion.
struct SuccessWaveView: View {
    /// The badge's centre, in this view's coordinates.
    var center: CGPoint
    /// The radius of the ring round the badge.
    var startRadius: CGFloat

    @Environment(\.colorScheme) private var colorScheme
    @State private var start = Date()
    @State private var isFinished = false

    var body: some View {
        if !isFinished {
            TimelineView(.animation) { context in
                let elapsed = context.date.timeIntervalSince(start)
                let style = SuccessWave.Style.style(for: colorScheme)
                Canvas { context, size in
                    let reach = SuccessWave.reachRadius(from: center, in: size)
                    guard let frame = SuccessWave.frame(at: elapsed, from: startRadius, reach: reach) else { return }
                    if style.isAdditive { context.blendMode = .plusLighter }
                    Self.drawGlow(frame, style: style, center: center, size: size, in: context)
                    Self.drawWave(frame, style: style, center: center, in: context)
                }
            }
            .allowsHitTesting(false)
            .accessibilityHidden(true)
            .task {
                try? await Task.sleep(for: .seconds(SuccessWave.duration))
                if !Task.isCancelled { isFinished = true }
            }
        }
    }

    private static let green = Color(.systemGreen)

    private static func circle(_ radius: CGFloat, around center: CGPoint) -> Path {
        Path(ellipseIn: CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2))
    }

    /// The haze behind the rim, the rim's soft band and its bright line.
    private static func drawWave(_ frame: SuccessWave.Frame, style: SuccessWave.Style,
                                 center: CGPoint, in context: GraphicsContext) {
        guard frame.waveOpacity > 0 else { return }
        let radius = frame.radius

        let hazeStrength = style.hazeOpacity * frame.waveOpacity
        let haze = Gradient(stops: [
            .init(color: green.opacity(0), location: 0),
            .init(color: green.opacity(hazeStrength * 0.3), location: 0.55),
            .init(color: green.opacity(hazeStrength), location: 1),
        ])
        let hazeStart = max(radius - SuccessWave.hazeWidth, 0)
        context.fill(circle(radius, around: center),
                     with: .radialGradient(haze, center: center, startRadius: hazeStart, endRadius: radius))

        let rimStrength = style.rimOpacity * frame.waveOpacity
        let rim = Gradient(stops: [
            .init(color: green.opacity(0), location: 0),
            .init(color: green.opacity(rimStrength), location: 0.5),
            .init(color: green.opacity(0), location: 1),
        ])
        let rimOuter = radius + SuccessWave.rimHalfWidth
        let rimInner = max(radius - SuccessWave.rimHalfWidth, 0)
        context.fill(circle(rimOuter, around: center),
                     with: .radialGradient(rim, center: center, startRadius: rimInner, endRadius: rimOuter))

        var core = context
        core.opacity = style.coreOpacity * frame.waveOpacity
        core.stroke(circle(radius, around: center), with: .color(green), lineWidth: SuccessWave.rimCoreWidth)
        if style.coreWhiteness > 0 {
            core.stroke(circle(radius, around: center), with: .color(.white.opacity(style.coreWhiteness)),
                        lineWidth: SuccessWave.rimCoreWidth)
        }
    }

    /// The glow along the sheet's outline, shown only where the ring has
    /// passed: a band fading inwards from each edge, and a taller one on the
    /// bottom edge. The system clips the sheet's corners, so the bands follow
    /// a plain rectangle.
    private static func drawGlow(_ frame: SuccessWave.Frame, style: SuccessWave.Style,
                                 center: CGPoint, size: CGSize, in context: GraphicsContext) {
        guard frame.glowOpacity > 0 else { return }
        var glow = context
        // A soft-edged disc as the clip: the glow fades in behind the rim
        // instead of ending on a hard arc once the rim itself has faded.
        let revealInner = max(frame.radius - SuccessWave.glowRevealFeather, 0)
        let reveal = Gradient(colors: [.black, .black.opacity(0)])
        glow.clipToLayer { layer in
            layer.fill(circle(frame.radius, around: center),
                       with: .radialGradient(reveal, center: center, startRadius: revealInner, endRadius: frame.radius))
        }
        let strength = style.glowOpacity * frame.glowOpacity
        let width = SuccessWave.glowWidth
        let outline = glowGradient(strength: strength * SuccessWave.glowOutlineShare)
        let bottom = glowGradient(strength: strength)
        let bottomHeight = SuccessWave.glowBottomHeight

        let top = CGRect(x: 0, y: 0, width: size.width, height: width)
        glow.fill(Path(top), with: .linearGradient(
            outline, startPoint: CGPoint(x: 0, y: top.minY), endPoint: CGPoint(x: 0, y: top.maxY)))
        let leading = CGRect(x: 0, y: 0, width: width, height: size.height)
        glow.fill(Path(leading), with: .linearGradient(
            outline, startPoint: CGPoint(x: leading.minX, y: 0), endPoint: CGPoint(x: leading.maxX, y: 0)))
        let trailing = CGRect(x: size.width - width, y: 0, width: width, height: size.height)
        glow.fill(Path(trailing), with: .linearGradient(
            outline, startPoint: CGPoint(x: trailing.maxX, y: 0), endPoint: CGPoint(x: trailing.minX, y: 0)))
        let low = CGRect(x: 0, y: size.height - bottomHeight, width: size.width, height: bottomHeight)
        glow.fill(Path(low), with: .linearGradient(
            bottom, startPoint: CGPoint(x: 0, y: low.maxY), endPoint: CGPoint(x: 0, y: low.minY)))
    }

    /// From the sheet's edge inwards: full strength, a quick drop, a long tail.
    private static func glowGradient(strength: Double) -> Gradient {
        Gradient(stops: [
            .init(color: green.opacity(strength), location: 0),
            .init(color: green.opacity(strength * 0.4), location: 0.3),
            .init(color: green.opacity(0), location: 1),
        ])
    }
}
