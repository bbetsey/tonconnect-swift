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

    /// Where the wave starts: on the ring round the success badge, which is
    /// a circle by then, at its success size.
    static var startRadius: CGFloat {
        WalletStatusIconMetrics.ringSize / 2 * WalletStatusIconMetrics.successScale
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
    /// The glow is drawn in strips this wide along the outline, each with its
    /// own depth and strength: what makes the landing uneven.
    static let landingStripWidth: CGFloat = 10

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
        /// The dots: white on a dark sheet. White does not show on a light
        /// one, so there they are a deep green, at this share of black in it.
        var dotDarkness: Double
        var dotOpacity: Double

        static let dark = Style(isAdditive: true, hazeOpacity: 0.5, rimOpacity: 0.85,
                                coreWhiteness: 0.55, coreOpacity: 0.9, glowOpacity: 0.9,
                                dotDarkness: 0, dotOpacity: 0.95)
        static let light = Style(isAdditive: false, hazeOpacity: 0.55, rimOpacity: 0.9,
                                 coreWhiteness: 0, coreOpacity: 1, glowOpacity: 0.95,
                                 dotDarkness: 0.45, dotOpacity: 0.9)

        static func style(for colorScheme: ColorScheme) -> Style {
            colorScheme == .dark ? .dark : .light
        }
    }
}

/// How the wave lands on the sheet's outline: not as an even band but like
/// liquid thrown at the walls. It is deepest and brightest along the bottom,
/// pools at the bottom corners, climbs the sides unevenly (higher on the
/// leading side) and then sinks back, and its inner boundary is wavy and
/// keeps moving. A pure function of the place on the outline and of time.
enum SuccessWaveLanding {
    enum Edge: CaseIterable { case top, bottom, leading, trailing }

    /// One strip of the glow: how far it reaches into the sheet, as a share
    /// of the edge's own depth, and how strong it is at the edge, 0...1.
    struct Strip: Equatable {
        var depth: CGFloat
        var strength: Double
    }

    /// The wavy boundary swings the depth by up to this share...
    static let depthSwing = 0.32
    /// ...and the strength by up to this share.
    static let strengthSwing = 0.18
    /// The pools at the bottom corners: how much deeper, and how wide, as a
    /// share of the bottom edge.
    static let cornerPoolDepth = 0.55
    static let cornerPoolWidth = 0.22
    /// How far up the sides the glow climbs, as a share of their height.
    static let leadingClimb = 0.85
    static let trailingClimb = 0.55
    /// By the time the glow has faded, the climb has sunk to this share.
    static let sunkClimb = 0.55
    /// The top edge only catches a little.
    static let topDepth: CGFloat = 0.7
    static let topStrength = 0.6

    /// A slow wobble in -1...1: three sines of different lengths along the
    /// edge, drifting at different speeds and in different directions.
    static func wobble(along position: Double, time: TimeInterval, phase: Double) -> Double {
        let first = sin(2 * .pi * (1.3 * position + 0.55 * time) + phase)
        let second = sin(2 * .pi * (2.9 * position - 0.8 * time) + phase * 2.3)
        let third = sin(2 * .pi * (5.1 * position + 1.25 * time) + phase * 4.1)
        return (first * 0.5 + second * 0.32 + third * 0.18)
    }

    /// How much of its climb a side has left, `sinceLanding` being the share
    /// of the glow's fade that has passed (0 while the ring still travels).
    static func climbShare(fadeFraction: Double) -> Double {
        let passed = min(max(fadeFraction, 0), 1)
        return 1 - (1 - sunkClimb) * passed
    }

    /// The strip at `position` along `edge`: 0...1 from the leading end for
    /// the top and the bottom, and from the bottom upwards for the sides.
    /// `time` counts from the wave leaving the badge.
    static func strip(on edge: Edge, at position: Double, time: TimeInterval, fadeFraction: Double) -> Strip {
        switch edge {
        case .bottom:
            let fromCorner = min(position, 1 - position)
            let pool = max(1 - fromCorner / cornerPoolWidth, 0)
            let wave = wobble(along: position, time: time, phase: 0.4)
            let depth = 0.8 + cornerPoolDepth * pool * pool + depthSwing * wave
            let strength = 0.82 + strengthSwing * wobble(along: position, time: time, phase: 1.7)
            return Strip(depth: CGFloat(max(depth, 0.3)), strength: min(max(strength, 0), 1))
        case .top:
            let wave = wobble(along: position, time: time, phase: 2.6)
            let depth = Double(topDepth) * (1 + depthSwing * wave)
            return Strip(depth: CGFloat(max(depth, 0.2)), strength: SuccessWave.glowOutlineShare * topStrength)
        case .leading:
            return sideStrip(climb: leadingClimb, phase: 3.3, at: position, time: time, fadeFraction: fadeFraction)
        case .trailing:
            return sideStrip(climb: trailingClimb, phase: 5.2, at: position, time: time, fadeFraction: fadeFraction)
        }
    }

    private static func sideStrip(climb: Double, phase: Double, at position: Double,
                                  time: TimeInterval, fadeFraction: Double) -> Strip {
        let reach = climb * climbShare(fadeFraction: fadeFraction)
        let wave = wobble(along: position, time: time, phase: phase)
        // 1 at the bottom of the side, 0 where the climb ends; the wobble
        // moves that end up and down.
        let level = min(max(1 - position / max(reach * (1 + 0.25 * wave), 0.05), 0), 1)
        let depth = 0.55 + 1.5 * level + depthSwing * wave
        let outline = SuccessWave.glowOutlineShare
        let strength = outline * 0.55 + (0.95 - outline * 0.55) * level
        return Strip(depth: CGFloat(max(depth, 0.2)), strength: min(max(strength, 0), 1))
    }
}

/// The dots of the success: on the inhale a multitude of them gathers out of
/// the surroundings into a halo round the icon, and on the exhale they are
/// thrown outward across the sheet, slowing and fading until the glow is gone.
/// Where each dot is and how bright is a pure function of time: the dots come
/// from a seeded generator and nothing is kept from frame to frame.
enum SuccessDots {
    static let count = 400
    static let seed: UInt64 = 0x5EED_D075
    /// They start appearing this long after the success...
    static let gatherStart: TimeInterval = 0.04
    /// ...are gathered when the wave leaves, and thrown out with it...
    static var scatterStart: TimeInterval { SuccessMorph.waveDelay }
    /// ...and the last of them is gone with the glow.
    static var end: TimeInterval { SuccessWave.duration }
    /// The halo: between these distances from the icon's centre (the icon is 34pt to its side).
    static let haloRadius: ClosedRange<CGFloat> = 50...72
    /// A dot appears this much farther out and is drawn in to the halo.
    static let gatherDistance: ClosedRange<CGFloat> = 22...80
    /// Thrown out, it ends this much farther than the halo.
    static let flingDistance: ClosedRange<CGFloat> = 50...340
    static let diameter: ClosedRange<CGFloat> = 1...2.4
    static let brightness: ClosedRange<Double> = 0.35...1
    /// A dot turns round the centre by up to this much on each leg, in radians.
    static let drift: ClosedRange<Double> = -0.35...0.35
    /// A dot may start its way in this late, as a share of the gathering.
    static let lag: ClosedRange<Double> = 0...0.45
    /// Of a thrown dot's brightness, this share lingers as the dust that fades last.
    static let dustShare = 0.3

    struct Dot: Equatable {
        var angle: Double
        var haloRadius: CGFloat
        var gatherDistance: CGFloat
        var flingDistance: CGFloat
        var diameter: CGFloat
        var brightness: Double
        var drift: Double
        var lag: Double
    }

    /// Where a dot is, from the centre, and how visible, 0...1.
    struct Placement: Equatable {
        var offset: CGSize
        var opacity: Double
    }

    static let dots = make(count: count, seed: seed)

    static func make(count: Int, seed: UInt64) -> [Dot] {
        var generator = SeededGenerator(state: seed)
        var dots: [Dot] = []
        dots.reserveCapacity(count)
        for _ in 0..<count {
            dots.append(Dot(
                angle: generator.next(in: 0...(2 * Double.pi)),
                haloRadius: CGFloat(generator.next(in: Double(haloRadius.lowerBound)...Double(haloRadius.upperBound))),
                gatherDistance: CGFloat(generator.next(
                    in: Double(gatherDistance.lowerBound)...Double(gatherDistance.upperBound))),
                flingDistance: CGFloat(generator.next(
                    in: Double(flingDistance.lowerBound)...Double(flingDistance.upperBound))),
                diameter: CGFloat(generator.next(in: Double(diameter.lowerBound)...Double(diameter.upperBound))),
                brightness: generator.next(in: brightness),
                drift: generator.next(in: drift),
                lag: generator.next(in: lag)))
        }
        return dots
    }

    /// The dot `elapsed` seconds after the success; `nil` before the dots
    /// appear and after they are gone.
    static func placement(of dot: Dot, at elapsed: TimeInterval) -> Placement? {
        guard elapsed >= gatherStart, elapsed < end else { return nil }
        let radius: CGFloat
        let angle: Double
        let opacity: Double
        if elapsed < scatterStart {
            let gathering = (elapsed - gatherStart) / (scatterStart - gatherStart)
            let own = min(max((gathering - dot.lag) / (1 - dot.lag), 0), 1)
            let left = (1 - own) * (1 - own)
            radius = dot.haloRadius + dot.gatherDistance * CGFloat(left)
            angle = dot.angle - dot.drift * left
            opacity = dot.brightness * own
        } else {
            let scattering = (elapsed - scatterStart) / (end - scatterStart)
            let left = 1 - scattering
            let thrown = 1 - left * left * left
            radius = dot.haloRadius + dot.flingDistance * CGFloat(thrown)
            angle = dot.angle + dot.drift * thrown
            let flash = left * left * left * left
            opacity = dot.brightness * (dustShare * left + (1 - dustShare) * flash)
        }
        let offset = CGSize(width: radius * CGFloat(cos(angle)), height: radius * CGFloat(sin(angle)))
        return Placement(offset: offset, opacity: opacity)
    }

    /// The centre the dots keep to: the icon's, which travels from where it
    /// waited to the badge's place over the inhale, on the layout's own curve.
    static func center(at elapsed: TimeInterval, from waiting: CGPoint, to badge: CGPoint) -> CGPoint {
        let fraction = min(max(elapsed / SuccessMorph.gatherDuration, 0), 1)
        let progress = CGFloat(TimingCurve.standard.progress(at: fraction))
        return CGPoint(x: waiting.x + (badge.x - waiting.x) * progress,
                       y: waiting.y + (badge.y - waiting.y) * progress)
    }

    /// SplitMix64: small, fast, and the same numbers on every run.
    struct SeededGenerator {
        var state: UInt64

        mutating func nextBits() -> UInt64 {
            state &+= 0x9E37_79B9_7F4A_7C15
            var mixed = state
            mixed = (mixed ^ (mixed >> 30)) &* 0xBF58_476D_1CE4_E5B9
            mixed = (mixed ^ (mixed >> 27)) &* 0x94D0_49BB_1331_11EB
            return mixed ^ (mixed >> 31)
        }

        /// A number in `range`, evenly spread.
        mutating func next(in range: ClosedRange<Double>) -> Double {
            let unit = Double(nextBits() >> 11) / Double(1 << 53)
            return range.lowerBound + (range.upperBound - range.lowerBound) * unit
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

/// The success wave and its dots, drawn once over the whole sheet: gradient
/// fills, one stroke and small discs in a `Canvas`, with no blur pass and no
/// shader. It takes no part in layout or hit testing and removes itself when
/// done. The sheet does not show it with Reduce Motion.
struct SuccessWaveView: View {
    /// The badge's centre, in this view's coordinates.
    var center: CGPoint
    /// Where the icon stood while pending: the dots gather round it as it travels.
    var waitingCenter: CGPoint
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
                    print("TEMP frame \(elapsed) \(CACurrentMediaTime()) \(size.width) \(size.height) \(center.x) \(center.y)")
                    if style.isAdditive { context.blendMode = .plusLighter }
                    let reach = SuccessWave.reachRadius(from: center, in: size)
                    if let frame = SuccessWave.frame(at: elapsed, from: startRadius, reach: reach) {
                        Self.drawGlow(frame, sinceLeaving: elapsed - SuccessWave.delay, style: style,
                                      center: center, size: size, in: context)
                        Self.drawWave(frame, style: style, center: center, in: context)
                    }
                    let dotsCenter = SuccessDots.center(at: elapsed, from: waitingCenter, to: center)
                    Self.drawDots(at: elapsed, style: style, center: dotsCenter, in: context)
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

    fileprivate static let green = Color(.systemGreen)

    fileprivate static func circle(_ radius: CGFloat, around center: CGPoint) -> Path {
        Path(ellipseIn: CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2))
    }

    /// The haze behind the rim, the rim's soft band and its bright line.
    fileprivate static func drawWave(_ frame: SuccessWave.Frame, style: SuccessWave.Style,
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
    /// passed. It is drawn in narrow strips fading inwards from each edge,
    /// each as deep and as strong as ``SuccessWaveLanding`` says for its place
    /// and this moment: an uneven, moving landing rather than an even band.
    /// The strips of two edges overlap in the corners, which is what pools
    /// there. The system clips the sheet's corners, so the strips follow a
    /// plain rectangle.
    fileprivate static func drawGlow(_ frame: SuccessWave.Frame, sinceLeaving time: TimeInterval,
                                 style: SuccessWave.Style, center: CGPoint, size: CGSize,
                                 in context: GraphicsContext) {
        guard frame.glowOpacity > 0, size.width > 0, size.height > 0 else { return }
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
        let fadeFraction = 1 - frame.glowOpacity
        let step = SuccessWave.landingStripWidth
        // One gradient for every strip; a strip's own strength is its opacity.
        let falloff = glowGradient(strength: 1)

        let columns = max(Int((size.width / step).rounded(.up)), 1)
        let columnWidth = size.width / CGFloat(columns)
        for column in 0..<columns {
            let position = (Double(column) + 0.5) / Double(columns)
            let x = CGFloat(column) * columnWidth
            let low = SuccessWaveLanding.strip(on: .bottom, at: position, time: time, fadeFraction: fadeFraction)
            let lowDepth = SuccessWave.glowBottomHeight * low.depth
            let lowRect = CGRect(x: x, y: size.height - lowDepth, width: columnWidth, height: lowDepth)
            fillStrip(lowRect, from: CGPoint(x: 0, y: lowRect.maxY), to: CGPoint(x: 0, y: lowRect.minY),
                      falloff: falloff, opacity: strength * low.strength, in: glow)
            let high = SuccessWaveLanding.strip(on: .top, at: position, time: time, fadeFraction: fadeFraction)
            let highDepth = SuccessWave.glowWidth * high.depth
            let highRect = CGRect(x: x, y: 0, width: columnWidth, height: highDepth)
            fillStrip(highRect, from: CGPoint(x: 0, y: highRect.minY), to: CGPoint(x: 0, y: highRect.maxY),
                      falloff: falloff, opacity: strength * high.strength, in: glow)
        }

        let rows = max(Int((size.height / step).rounded(.up)), 1)
        let rowHeight = size.height / CGFloat(rows)
        for row in 0..<rows {
            // Sides are measured from the bottom upwards.
            let position = (Double(row) + 0.5) / Double(rows)
            let y = size.height - CGFloat(row + 1) * rowHeight
            let near = SuccessWaveLanding.strip(on: .leading, at: position, time: time, fadeFraction: fadeFraction)
            let nearDepth = SuccessWave.glowWidth * near.depth
            let nearRect = CGRect(x: 0, y: y, width: nearDepth, height: rowHeight)
            fillStrip(nearRect, from: CGPoint(x: nearRect.minX, y: 0), to: CGPoint(x: nearRect.maxX, y: 0),
                      falloff: falloff, opacity: strength * near.strength, in: glow)
            let far = SuccessWaveLanding.strip(on: .trailing, at: position, time: time, fadeFraction: fadeFraction)
            let farDepth = SuccessWave.glowWidth * far.depth
            let farRect = CGRect(x: size.width - farDepth, y: y, width: farDepth, height: rowHeight)
            fillStrip(farRect, from: CGPoint(x: farRect.maxX, y: 0), to: CGPoint(x: farRect.minX, y: 0),
                      falloff: falloff, opacity: strength * far.strength, in: glow)
        }
    }

    fileprivate static func fillStrip(_ rect: CGRect, from edge: CGPoint, to inner: CGPoint,
                                  falloff: Gradient, opacity: Double, in context: GraphicsContext) {
        guard opacity > 0.004, rect.width > 0, rect.height > 0 else { return }
        var strip = context
        strip.opacity = opacity
        strip.fill(Path(rect), with: .linearGradient(falloff, startPoint: edge, endPoint: inner))
    }

    /// The dots: small discs, white on a dark sheet and deep green on a light one.
    fileprivate static func drawDots(at elapsed: TimeInterval, style: SuccessWave.Style,
                                 center: CGPoint, in context: GraphicsContext) {
        guard elapsed >= SuccessDots.gatherStart, elapsed < SuccessDots.end else { return }
        let color = style.dotDarkness > 0
            ? Color(red: 0.1 * (1 - style.dotDarkness), green: 0.62 * (1 - style.dotDarkness * 0.4),
                    blue: 0.25 * (1 - style.dotDarkness))
            : Color.white
        for dot in SuccessDots.dots {
            guard let placement = SuccessDots.placement(of: dot, at: elapsed), placement.opacity > 0.01 else { continue }
            let rect = CGRect(x: center.x + placement.offset.width - dot.diameter / 2,
                              y: center.y + placement.offset.height - dot.diameter / 2,
                              width: dot.diameter, height: dot.diameter)
            context.fill(Path(ellipseIn: rect), with: .color(color.opacity(placement.opacity * style.dotOpacity)))
        }
    }

    /// From the sheet's edge inwards: full strength, a quick drop, a long tail.
    fileprivate static func glowGradient(strength: Double) -> Gradient {
        Gradient(stops: [
            .init(color: green.opacity(strength), location: 0),
            .init(color: green.opacity(strength * 0.4), location: 0.3),
            .init(color: green.opacity(0), location: 1),
        ])
    }
}

/// Draws one moment of the wave, the glow and the dots while the operation is
/// still pending, all but invisibly. The first time these are drawn after an
/// install the renderer takes a fraction of a second to get ready for them;
/// paid here, while the sheet only waits, it is not paid in the middle of the
/// success. It is drawn once, not on a timeline.
struct SuccessWaveWarmUpView: View {
    /// The badge's centre, in this view's coordinates.
    var center: CGPoint

    @Environment(\.colorScheme) private var colorScheme

    /// Faint enough not to be seen, present enough to be drawn.
    static let opacity = 0.01
    /// A moment when the ring, the glow and the dots are all on the sheet.
    static var sampleMoment: TimeInterval { SuccessWave.delay + SuccessWave.travelDuration * 0.7 }

    var body: some View {
        let style = SuccessWave.Style.style(for: colorScheme)
        Canvas { context, size in
            if style.isAdditive { context.blendMode = .plusLighter }
            let elapsed = Self.sampleMoment
            let reach = SuccessWave.reachRadius(from: center, in: size)
            let start = SuccessWave.startRadius
            if let frame = SuccessWave.frame(at: elapsed, from: start, reach: reach) {
                SuccessWaveView.drawGlow(frame, sinceLeaving: elapsed - SuccessWave.delay, style: style,
                                         center: center, size: size, in: context)
                SuccessWaveView.drawWave(frame, style: style, center: center, in: context)
            }
            SuccessWaveView.drawDots(at: elapsed, style: style, center: center, in: context)
        }
        .opacity(Self.opacity)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}
