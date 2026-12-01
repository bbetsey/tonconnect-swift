import SwiftUI

/// The numbers of the success wave on the operation sheet: a ring that leaves
/// the ring round the success badge, runs into the sheet's edges
/// (``SuccessWaveCollision``) and stays on its outline as a glow
/// (``SuccessWaveLanding``). Our own effect, not upstream's. Everything here is a pure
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

    /// How long after leaving the badge the ring's radius is `radius`: the
    /// inverse of ``frame(at:from:reach:)``. Nothing for a radius inside the
    /// badge's ring, the whole travel for one the ring never grows to.
    static func travelTime(toRadius radius: CGFloat, from startRadius: CGFloat, reach: CGFloat) -> TimeInterval {
        let end = max(reach, startRadius) + glowRevealFeather
        guard radius > startRadius else { return 0 }
        guard radius < end else { return travelDuration }
        let progress = Double((radius - startRadius) / (end - startRadius))
        return travelDuration * travelCurve.fraction(atProgress: progress)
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

extension TimingCurve {
    /// The share of the duration (0...1) at which the curve reaches `progress`
    /// (0...1): ``progress(at:)`` the other way round. For curves that only rise.
    func fraction(atProgress progress: Double) -> Double {
        if progress <= 0 { return 0 }
        if progress >= 1 { return 1 }
        func coordinate(_ t: Double, _ a: Double, _ b: Double) -> Double {
            let u = 1 - t
            return 3 * u * u * t * a + 3 * u * t * t * b + t * t * t
        }
        var low = 0.0
        var high = 1.0
        var t = progress
        for _ in 0..<40 {
            let y = coordinate(t, y1, y2)
            if abs(y - progress) < 1e-7 { break }
            if y < progress { low = t } else { high = t }
            t = (low + high) / 2
        }
        return coordinate(t, x1, x2)
    }
}

/// The wave's collision with the sheet's edges. The front does not pass
/// through an edge: in every direction it travels to the edge and no further,
/// slowing into it over the last stretch, so the ring flattens against a wall
/// instead of being cut by it. Each edge is hit at its own moment, the nearest
/// first, at the foot of the perpendicular from the badge. There the wall
/// flashes, and from there the glow runs along the wall both ways, fast at
/// first and slowing, swollen where it has just arrived and settling behind.
/// A faint ripple comes back off the wall. Pure functions of place and time.
enum SuccessWaveCollision {
    typealias Edge = SuccessWaveLanding.Edge

    /// The front slows into a wall over this distance before it.
    static let squashWidth: CGFloat = 18
    /// How many directions the front is traced in.
    static let directions = 180
    /// The rim dies away over this much of the ring's further growth once
    /// it rests on a wall, and is drawn in this many steps of strength.
    static let rimRestFade: CGFloat = 26
    static let rimSteps = 8
    /// The flash at the point of impact: how far it spreads along the wall
    /// (the bell's width) and how fast it dies away.
    static let flashWidth: CGFloat = 56
    static let flashDuration: TimeInterval = 0.13
    /// The flash at its strongest, on the nearest wall: a collision that is felt, not a bang.
    static let flashStrength = 1.0
    /// The glow takes this long to appear where the front has just arrived,
    /// and tapers to nothing over ``arrivalTaper`` at the head of its run...
    static let arrivalDuration: TimeInterval = 0.1
    static let arrivalTaper: CGFloat = 30
    /// It starts at this share of its depth and grows inwards from the wall as it appears.
    static let arrivalDepthShare = 0.1
    /// ...swollen by this share of its depth, settling back this fast: the wall's recoil.
    static let recoilDepth = 0.15
    static let recoilDuration: TimeInterval = 0.15
    /// The flash also shows as a bright line on the wall itself, this thick.
    static let lineWidth: CGFloat = 2.5
    /// The line fades out over this distance before a corner of the sheet,
    /// whose rounding is the system's.
    static let lineCornerFade: CGFloat = 48
    /// The run along a wall is uneven: a place may be reached as if it were
    /// this share nearer or farther along.
    static let runUnevenness = 0.12
    /// The ripple off a wall: its strength at the moment of impact, and how
    /// far it comes back into the sheet before it is gone.
    static let reboundStrength = 0.06
    static let reboundReach: CGFloat = 36

    /// How far the wall of `edge` is from `center`, along the perpendicular.
    static func wallDistance(to edge: Edge, from center: CGPoint, in size: CGSize) -> CGFloat {
        switch edge {
        case .top: return center.y
        case .bottom: return size.height - center.y
        case .leading: return center.x
        case .trailing: return size.width - center.x
        }
    }

    /// The nearest wall's distance: the first impact.
    static func nearestWallDistance(from center: CGPoint, in size: CGSize) -> CGFloat {
        Edge.allCases.map { wallDistance(to: $0, from: center, in: size) }.min() ?? 0
    }

    /// How far the sheet's boundary is from `center` in the direction `angle`
    /// (radians, 0 towards trailing, growing towards the bottom). The sheet is
    /// taken as a plain rectangle: the system rounds and clips its corners.
    static func boundaryDistance(towards angle: Double, from center: CGPoint, in size: CGSize) -> CGFloat {
        let dx = CGFloat(cos(angle))
        let dy = CGFloat(sin(angle))
        var distance = CGFloat.greatestFiniteMagnitude
        if dx > 1e-9 { distance = min(distance, (size.width - center.x) / dx) }
        if dx < -1e-9 { distance = min(distance, center.x / -dx) }
        if dy > 1e-9 { distance = min(distance, (size.height - center.y) / dy) }
        if dy < -1e-9 { distance = min(distance, center.y / -dy) }
        return max(distance, 0)
    }

    /// Where the front is in a direction whose boundary is `boundary` away,
    /// for a ring of `radius`: the ring itself while it is short of the wall,
    /// then slowing over ``squashWidth`` on each side of it, then on the wall
    /// and no further.
    static func frontDistance(radius: CGFloat, boundary: CGFloat) -> CGFloat {
        let knee = min(squashWidth, boundary / 2)
        guard knee > 0 else { return min(radius, boundary) }
        if radius <= boundary - knee { return radius }
        if radius >= boundary + knee { return boundary }
        let short = boundary + knee - radius
        return boundary - short * short / (4 * knee)
    }

    /// How much of the rim is left in that direction, 0...1: all of it while
    /// the front travels, dying away over ``rimRestFade`` once it has come to
    /// rest on the wall, where the glow takes over.
    static func rimShare(radius: CGFloat, boundary: CGFloat) -> Double {
        let resting = radius - boundary - min(squashWidth, boundary / 2)
        guard resting > 0 else { return 1 }
        return exp(-Double(resting / rimRestFade))
    }

    /// How far along a wall, each way from the point of impact, a ring of
    /// `radius` has run: nothing before the impact, then fast, then slowing.
    static func spread(radius: CGFloat, wallDistance: CGFloat) -> CGFloat {
        guard radius > wallDistance else { return 0 }
        return (radius * radius - wallDistance * wallDistance).squareRoot()
    }

    /// The radius at which the ring reaches the place `along` the wall from the point of impact.
    static func arrivalRadius(wallDistance: CGFloat, along: CGFloat) -> CGFloat {
        (wallDistance * wallDistance + along * along).squareRoot()
    }

    /// How hard a wall is hit, 0...1: the nearest wall in full, a farther one
    /// by as much less as the ring has thinned on its way there.
    static func impactStrength(wallDistance: CGFloat, nearest: CGFloat) -> Double {
        guard wallDistance > 0, nearest > 0 else { return 1 }
        return Double(min(nearest / wallDistance, 1))
    }

    /// The flash `age` seconds after a wall was hit, `along` it from the point of impact, 0...1.
    static func flash(age: TimeInterval, along: CGFloat) -> Double {
        guard age >= 0 else { return 0 }
        let offset = Double(along / flashWidth)
        return exp(-offset * offset / 2) * exp(-age / flashDuration)
    }

    /// What the collision does to one place on a wall at one moment.
    struct Arrival: Equatable {
        /// How much of the glow is there yet, 0...1.
        var reveal: Double
        /// How much deeper than settled the glow is, as a share of its depth.
        var swell: Double
        /// The flash of the impact reaching this place, 0...1.
        var flash: Double
        /// The flash as a bright line on the wall itself, 0...1.
        var line: Double

        static let none = Arrival(reveal: 0, swell: 0, flash: 0, line: 0)
    }

    /// One wall as the ring meets it.
    struct Wall: Equatable {
        /// Its distance from the badge, along the perpendicular.
        var distance: CGFloat
        /// When the ring reaches it, counted from the ring leaving the badge.
        var impactTime: TimeInterval
        /// How hard it is hit, 0...1.
        var strength: Double
    }

    /// The four walls of a sheet of `size` for a ring that leaves `center` at `startRadius`.
    struct Walls: Equatable {
        var top: Wall
        var bottom: Wall
        var leading: Wall
        var trailing: Wall

        subscript(edge: Edge) -> Wall {
            switch edge {
            case .top: return top
            case .bottom: return bottom
            case .leading: return leading
            case .trailing: return trailing
            }
        }
    }

    static func walls(from center: CGPoint, in size: CGSize, startRadius: CGFloat) -> Walls {
        Walls(top: wall(.top, from: center, in: size, startRadius: startRadius),
              bottom: wall(.bottom, from: center, in: size, startRadius: startRadius),
              leading: wall(.leading, from: center, in: size, startRadius: startRadius),
              trailing: wall(.trailing, from: center, in: size, startRadius: startRadius))
    }

    static func wall(_ edge: Edge, from center: CGPoint, in size: CGSize, startRadius: CGFloat) -> Wall {
        let distance = wallDistance(to: edge, from: center, in: size)
        let reach = SuccessWave.reachRadius(from: center, in: size)
        return Wall(distance: distance,
                    impactTime: SuccessWave.travelTime(toRadius: distance, from: startRadius, reach: reach),
                    strength: impactStrength(wallDistance: distance,
                                             nearest: nearestWallDistance(from: center, in: size)))
    }

    /// The place `along` the wall from its point of impact, `time` seconds
    /// after the ring left the badge, the ring having grown to `radius`.
    /// `unevenness` (-1...1) is that place's own share of ``runUnevenness``;
    /// `startRadius` and `reach` are the ring's.
    static func arrival(on wall: Wall, along: CGFloat, time: TimeInterval, radius: CGFloat, unevenness: Double,
                        startRadius: CGFloat, reach: CGFloat) -> Arrival {
        let felt = abs(along) * CGFloat(1 + runUnevenness * min(max(unevenness, -1), 1))
        let arrivalRadius = arrivalRadius(wallDistance: wall.distance, along: felt)
        let age = time - SuccessWave.travelTime(toRadius: arrivalRadius, from: startRadius, reach: reach)
        let behindHead = spread(radius: radius, wallDistance: wall.distance) - felt
        guard age > 0, behindHead > 0 else { return .none }
        let appeared = min(age / arrivalDuration, 1)
        let tapered = Double(min(behindHead / arrivalTaper, 1))
        let reveal = appeared * appeared * (3 - 2 * appeared) * tapered * tapered * (3 - 2 * tapered)
        let flash = flashStrength * wall.strength * Self.flash(age: time - wall.impactTime, along: along)
        return Arrival(reveal: reveal,
                       swell: recoilDepth * wall.strength * exp(-age / recoilDuration),
                       flash: flash,
                       line: flash * tapered)
    }

    /// How strong the ripple off a wall is once the ring has grown to `radius`, 0...1.
    static func rebound(radius: CGFloat, wall: Wall) -> Double {
        let past = radius - wall.distance
        guard past > 0 else { return 0 }
        return reboundStrength * wall.strength * wall.strength * exp(-Double(past / reboundReach))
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
    static let cornerPoolDepth = 0.25
    static let cornerPoolWidth = 0.3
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
    /// ...and the last of them outlives the glow by ``lingerDuration``, as
    /// dust still settling; that is still before the sheet dismisses itself.
    static let lingerDuration: TimeInterval = 0.35
    static var end: TimeInterval { SuccessWave.duration + lingerDuration }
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
    static let dustShare = 0.4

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
                    if style.isAdditive { context.blendMode = .plusLighter }
                    let reach = SuccessWave.reachRadius(from: center, in: size)
                    if let frame = SuccessWave.frame(at: elapsed, from: startRadius, reach: reach) {
                        let scene = Scene(center: center, size: size, startRadius: startRadius, reach: reach,
                                          walls: SuccessWaveCollision.walls(from: center, in: size,
                                                                            startRadius: startRadius))
                        Self.drawGlow(frame, sinceLeaving: elapsed - SuccessWave.delay, style: style,
                                      scene: scene, in: context)
                        Self.drawWave(frame, style: style, scene: scene, in: context)
                    }
                    let dotsCenter = SuccessDots.center(at: elapsed, from: waitingCenter, to: center)
                    Self.drawDots(at: elapsed, style: style, center: dotsCenter, in: context)
                }
            }
            .allowsHitTesting(false)
            .accessibilityHidden(true)
            .task {
                try? await Task.sleep(for: .seconds(max(SuccessWave.duration, SuccessDots.end)))
                if !Task.isCancelled { isFinished = true }
            }
        }
    }

    fileprivate static let green = Color(.systemGreen)

    fileprivate static func circle(_ radius: CGFloat, around center: CGPoint) -> Path {
        Path(ellipseIn: CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2))
    }

    /// The sheet as the wave meets it: where the ring leaves, how big the
    /// sheet is, and its four walls.
    fileprivate struct Scene {
        var center: CGPoint
        var size: CGSize
        var startRadius: CGFloat
        var reach: CGFloat
        var walls: SuccessWaveCollision.Walls
    }

    /// The haze behind the front, the soft band of the rim and its bright
    /// line, and the ripples off the walls. The front is traced direction by
    /// direction and stops at the walls; of the rim only the parts still
    /// travelling are drawn, the walls' own light being the glow's.
    fileprivate static func drawWave(_ frame: SuccessWave.Frame, style: SuccessWave.Style,
                                     scene: Scene, in context: GraphicsContext) {
        guard frame.waveOpacity > 0, scene.size.width > 0, scene.size.height > 0 else { return }
        let radius = frame.radius
        let center = scene.center

        let count = SuccessWaveCollision.directions
        var points: [CGPoint] = []
        var rest: [Double] = []
        points.reserveCapacity(count)
        rest.reserveCapacity(count)
        for index in 0..<count {
            let angle = 2 * Double.pi * Double(index) / Double(count)
            let boundary = SuccessWaveCollision.boundaryDistance(towards: angle, from: center, in: scene.size)
            let distance = SuccessWaveCollision.frontDistance(radius: radius, boundary: boundary)
            points.append(CGPoint(x: center.x + distance * CGFloat(cos(angle)),
                                  y: center.y + distance * CGFloat(sin(angle))))
            rest.append(SuccessWaveCollision.rimShare(radius: radius, boundary: boundary))
        }
        var front = Path()
        front.addLines(points)
        front.closeSubpath()
        // The rim, one path for each step of its strength: full where it
        // still travels, dying away where it has come to rest on a wall.
        let steps = SuccessWaveCollision.rimSteps
        var rimPaths = [Path](repeating: Path(), count: steps + 1)
        var openStep = -1
        for from in 0..<count {
            let to = (from + 1) % count
            let step = Int(((rest[from] + rest[to]) / 2 * Double(steps)).rounded())
            if step != openStep {
                rimPaths[step].move(to: points[from])
                openStep = step
            }
            rimPaths[step].addLine(to: points[to])
        }

        let hazeStrength = style.hazeOpacity * frame.waveOpacity
        let haze = Gradient(stops: [
            .init(color: green.opacity(0), location: 0),
            .init(color: green.opacity(hazeStrength * 0.3), location: 0.55),
            .init(color: green.opacity(hazeStrength), location: 1),
        ])
        let hazeStart = max(radius - SuccessWave.hazeWidth, 0)
        context.fill(front, with: .radialGradient(haze, center: center, startRadius: hazeStart, endRadius: radius))

        // The soft band: five strokes, widest and faintest first, adding up
        // to the rim's strength on its bright line; then the line itself.
        let rimStrength = style.rimOpacity * frame.waveOpacity
        let band = SuccessWave.rimHalfWidth * 2
        let coreStyle = StrokeStyle(lineWidth: SuccessWave.rimCoreWidth, lineJoin: .round)
        for step in 1...steps where !rimPaths[step].isEmpty {
            let share = Double(step) / Double(steps)
            let path = rimPaths[step]
            for (width, strength) in [(1.0, 0.14), (0.8, 0.16), (0.6, 0.2), (0.4, 0.22), (0.2, 0.28)] {
                context.stroke(path, with: .color(green.opacity(rimStrength * strength * share)),
                               style: StrokeStyle(lineWidth: band * width, lineJoin: .round))
            }
            var core = context
            core.opacity = style.coreOpacity * frame.waveOpacity * share
            core.stroke(path, with: .color(green), style: coreStyle)
            if style.coreWhiteness > 0 {
                core.stroke(path, with: .color(.white.opacity(style.coreWhiteness)), style: coreStyle)
            }
        }

        // The ripples: what came back off each wall, a ring about the badge's
        // mirror image in it.
        for edge in SuccessWaveCollision.Edge.allCases {
            let strength = SuccessWaveCollision.rebound(radius: radius, wall: scene.walls[edge])
                * rimStrength
            guard strength > 0.01 else { continue }
            let mirrored: CGPoint
            switch edge {
            case .top: mirrored = CGPoint(x: center.x, y: -center.y)
            case .bottom: mirrored = CGPoint(x: center.x, y: 2 * scene.size.height - center.y)
            case .leading: mirrored = CGPoint(x: -center.x, y: center.y)
            case .trailing: mirrored = CGPoint(x: 2 * scene.size.width - center.x, y: center.y)
            }
            let ripple = circle(radius, around: mirrored)
            context.stroke(ripple, with: .color(green.opacity(strength * 0.45)), lineWidth: 14)
            context.stroke(ripple, with: .color(green.opacity(strength * 0.55)), lineWidth: 5)
        }
    }

    /// The glow along the sheet's outline. A place on a wall lights when the
    /// front arrives there, so the glow starts at each wall's point of impact
    /// and runs along the wall, swollen and with a bright line on the wall
    /// where it has just arrived (``SuccessWaveCollision``). It is drawn in
    /// narrow strips fading inwards from each edge, each as deep and as
    /// strong as ``SuccessWaveLanding`` says for its place and this moment: an
    /// uneven, moving landing rather than an even band. The strips of two
    /// edges overlap in the corners, which is what pools there. The system
    /// clips the sheet's corners, so the strips follow a plain rectangle.
    fileprivate static func drawGlow(_ frame: SuccessWave.Frame, sinceLeaving time: TimeInterval,
                                     style: SuccessWave.Style, scene: Scene, in context: GraphicsContext) {
        let size = scene.size
        guard frame.glowOpacity > 0, size.width > 0, size.height > 0 else { return }
        let strength = style.glowOpacity * frame.glowOpacity
        let lineStrength = style.coreOpacity * frame.glowOpacity
        let fadeFraction = 1 - frame.glowOpacity
        let step = SuccessWave.landingStripWidth
        // One gradient for every strip; a strip's own strength is its opacity.
        let falloff = glowGradient(strength: 1)

        // One wall, strip by strip. `coordinate` is a strip's middle along the
        // wall, `rect` its place for a depth, `gradient` the direction the
        // glow fades in, `onWall` the stretch of the wall between two coordinates.
        func drawEdge(_ edge: SuccessWaveLanding.Edge, count: Int, length: CGFloat, foot: CGFloat,
                      fullDepth: CGFloat, phase: Double,
                      coordinate: (Int) -> CGFloat, position: (Int) -> Double,
                      rect: (Int, CGFloat) -> CGRect, gradient: (CGRect) -> (CGPoint, CGPoint),
                      onWall: (CGFloat, CGFloat) -> CGRect, wallPoint: (CGFloat) -> CGPoint) {
            let wall = scene.walls[edge]
            var lines: [(at: CGFloat, strength: Double)] = []
            lines.reserveCapacity(count + 2)
            for index in 0..<count {
                let place = position(index)
                let middle = coordinate(index)
                let arrival = SuccessWaveCollision.arrival(
                    on: wall, along: middle - foot, time: time, radius: frame.radius,
                    unevenness: SuccessWaveLanding.wobble(along: place, time: 0, phase: phase),
                    startRadius: scene.startRadius, reach: scene.reach)
                let fromCorner = min(middle, length - middle) / SuccessWaveCollision.lineCornerFade
                let nearCorner = Double(min(max(fromCorner, 0), 1))
                lines.append((middle, arrival.line * nearCorner * nearCorner * (3 - 2 * nearCorner)))
                guard arrival.reveal > 0 else { continue }
                let strip = SuccessWaveLanding.strip(on: edge, at: place, time: time, fadeFraction: fadeFraction)
                let grown = SuccessWaveCollision.arrivalDepthShare
                    + (1 - SuccessWaveCollision.arrivalDepthShare) * arrival.reveal
                let depth = fullDepth * strip.depth * CGFloat(grown * (1 + arrival.swell + 0.8 * arrival.flash))
                let own = min(strip.strength * (1 + 0.5 * arrival.swell) + 0.75 * arrival.flash, 1) * arrival.reveal
                let stripRect = rect(index, depth)
                let (edgePoint, innerPoint) = gradient(stripRect)
                fillStrip(stripRect, from: edgePoint, to: innerPoint, falloff: falloff,
                          opacity: strength * own, in: context)
            }
            // The bright line on the wall, shaded from one strip's middle to the next.
            guard let first = lines.first, let last = lines.last else { return }
            let ends = [(at: first.at < last.at ? 0 : length, strength: first.strength)] + lines
                + [(at: first.at < last.at ? length : 0, strength: last.strength)]
            for (from, to) in zip(ends, ends.dropFirst()) {
                let near = from.strength * lineStrength
                let far = to.strength * lineStrength
                guard max(near, far) > 0.02, from.at != to.at else { continue }
                let stretch = Path(onWall(min(from.at, to.at), max(from.at, to.at)))
                let start = wallPoint(from.at)
                let end = wallPoint(to.at)
                context.fill(stretch, with: .linearGradient(
                    Gradient(colors: [green.opacity(near), green.opacity(far)]), startPoint: start, endPoint: end))
                if style.coreWhiteness > 0 {
                    context.fill(stretch, with: .linearGradient(
                        Gradient(colors: [.white.opacity(near * style.coreWhiteness),
                                          .white.opacity(far * style.coreWhiteness)]),
                        startPoint: start, endPoint: end))
                }
            }
        }

        let thickness = SuccessWaveCollision.lineWidth
        let columns = max(Int((size.width / step).rounded(.up)), 1)
        let columnWidth = size.width / CGFloat(columns)
        let column: (Int) -> CGFloat = { (CGFloat($0) + 0.5) * columnWidth }
        let alongWidth: (Int) -> Double = { (Double($0) + 0.5) / Double(columns) }
        drawEdge(.bottom, count: columns, length: size.width, foot: scene.center.x,
                 fullDepth: SuccessWave.glowBottomHeight, phase: 0.9, coordinate: column, position: alongWidth,
                 rect: { CGRect(x: CGFloat($0) * columnWidth, y: size.height - $1, width: columnWidth, height: $1) },
                 gradient: { (CGPoint(x: 0, y: $0.maxY), CGPoint(x: 0, y: $0.minY)) },
                 onWall: { CGRect(x: $0, y: size.height - thickness, width: $1 - $0, height: thickness) },
                 wallPoint: { CGPoint(x: $0, y: 0) })
        drawEdge(.top, count: columns, length: size.width, foot: scene.center.x,
                 fullDepth: SuccessWave.glowWidth, phase: 2.1, coordinate: column, position: alongWidth,
                 rect: { CGRect(x: CGFloat($0) * columnWidth, y: 0, width: columnWidth, height: $1) },
                 gradient: { (CGPoint(x: 0, y: $0.minY), CGPoint(x: 0, y: $0.maxY)) },
                 onWall: { CGRect(x: $0, y: 0, width: $1 - $0, height: thickness) },
                 wallPoint: { CGPoint(x: $0, y: 0) })

        // Sides are measured from the bottom upwards.
        let rows = max(Int((size.height / step).rounded(.up)), 1)
        let rowHeight = size.height / CGFloat(rows)
        let row: (Int) -> CGFloat = { size.height - (CGFloat($0) + 0.5) * rowHeight }
        let alongHeight: (Int) -> Double = { (Double($0) + 0.5) / Double(rows) }
        let rowTop: (Int) -> CGFloat = { size.height - CGFloat($0 + 1) * rowHeight }
        drawEdge(.leading, count: rows, length: size.height, foot: scene.center.y,
                 fullDepth: SuccessWave.glowWidth, phase: 3.8, coordinate: row, position: alongHeight,
                 rect: { CGRect(x: 0, y: rowTop($0), width: $1, height: rowHeight) },
                 gradient: { (CGPoint(x: $0.minX, y: 0), CGPoint(x: $0.maxX, y: 0)) },
                 onWall: { CGRect(x: 0, y: $0, width: thickness, height: $1 - $0) },
                 wallPoint: { CGPoint(x: 0, y: $0) })
        drawEdge(.trailing, count: rows, length: size.height, foot: scene.center.y,
                 fullDepth: SuccessWave.glowWidth, phase: 5.9, coordinate: row, position: alongHeight,
                 rect: { CGRect(x: size.width - $1, y: rowTop($0), width: $1, height: rowHeight) },
                 gradient: { (CGPoint(x: $0.maxX, y: 0), CGPoint(x: $0.minX, y: 0)) },
                 onWall: { CGRect(x: size.width - thickness, y: $0, width: thickness, height: $1 - $0) },
                 wallPoint: { CGPoint(x: 0, y: $0) })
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
    /// A moment when the ring, the ripples, the glow and the dots are all on
    /// the sheet: the ring has met the walls and is still short of the corners.
    static var sampleMoment: TimeInterval { SuccessWave.delay + SuccessWave.travelDuration * 0.45 }

    var body: some View {
        let style = SuccessWave.Style.style(for: colorScheme)
        Canvas { context, size in
            if style.isAdditive { context.blendMode = .plusLighter }
            let elapsed = Self.sampleMoment
            let reach = SuccessWave.reachRadius(from: center, in: size)
            let start = SuccessWave.startRadius
            if let frame = SuccessWave.frame(at: elapsed, from: start, reach: reach) {
                let scene = SuccessWaveView.Scene(
                    center: center, size: size, startRadius: start, reach: reach,
                    walls: SuccessWaveCollision.walls(from: center, in: size, startRadius: start))
                SuccessWaveView.drawGlow(frame, sinceLeaving: elapsed - SuccessWave.delay, style: style,
                                         scene: scene, in: context)
                SuccessWaveView.drawWave(frame, style: style, scene: scene, in: context)
            }
            SuccessWaveView.drawDots(at: elapsed, style: style, center: center, in: context)
        }
        .opacity(Self.opacity)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}
