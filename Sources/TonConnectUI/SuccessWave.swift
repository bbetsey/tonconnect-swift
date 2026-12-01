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
    static let glowWidth: CGFloat = 76
    /// How far it reaches from the bottom edge, where it is strongest.
    static let glowBottomHeight: CGFloat = 170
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
        /// The glow's greens (``SuccessWaveGlow``): the body of the glow
        /// drifts between `glowBody` and `glowDrift` along the outline, turns
        /// towards `glowDeep` where it reaches far into the sheet, and is
        /// `glowHot` on the wall itself and in the flash.
        var glowBody: SuccessWaveGlow.Tint
        var glowDrift: SuccessWaveGlow.Tint
        var glowDeep: SuccessWaveGlow.Tint
        var glowHot: SuccessWaveGlow.Tint

        /// Added light: the hot edge is a pale lime that burns towards white
        /// over the green under it; inwards the green cools towards teal.
        static let dark = Style(isAdditive: true, hazeOpacity: 0.5, rimOpacity: 0.85,
                                coreWhiteness: 0.55, coreOpacity: 0.9, glowOpacity: 0.95,
                                dotDarkness: 0, dotOpacity: 0.95,
                                glowBody: .init(red: 0.19, green: 0.82, blue: 0.35),
                                glowDrift: .init(red: 0.08, green: 0.82, blue: 0.50),
                                glowDeep: .init(red: 0.0, green: 0.60, blue: 0.38),
                                glowHot: .init(red: 0.70, green: 1.0, blue: 0.42))
        /// Laid over a light sheet a pale lime would vanish, so the hot edge
        /// is a saturated yellow-green and the depths a darker sea green.
        static let light = Style(isAdditive: false, hazeOpacity: 0.55, rimOpacity: 0.9,
                                 coreWhiteness: 0, coreOpacity: 1, glowOpacity: 1,
                                 dotDarkness: 0.45, dotOpacity: 0.9,
                                 glowBody: .init(red: 0.20, green: 0.78, blue: 0.35),
                                 glowDrift: .init(red: 0.0, green: 0.72, blue: 0.52),
                                 glowDeep: .init(red: 0.0, green: 0.60, blue: 0.45),
                                 glowHot: .init(red: 0.48, green: 0.86, blue: 0.10))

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
/// first and slowing. Nothing comes back off a wall: the wave dies on it and
/// its light stays there (``SuccessWaveGlow``). Pure functions of place and time.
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
    /// The flash also shows as a bright line on the wall itself, this thick.
    static let lineWidth: CGFloat = 2.5
    /// The line fades out over this distance before a corner of the sheet,
    /// whose rounding is the system's.
    static let lineCornerFade: CGFloat = 48
    /// The run along a wall is uneven: a place may be reached as if it were
    /// this share nearer or farther along.
    static let runUnevenness = 0.12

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
        /// The flash of the impact reaching this place, 0...1.
        var flash: Double
        /// The flash as a bright line on the wall itself, 0...1.
        var line: Double

        static let none = Arrival(reveal: 0, flash: 0, line: 0)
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
        return Arrival(reveal: reveal, flash: flash, line: flash * tapered)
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
    static let depthSwing = 0.5
    /// ...and the strength by up to this share.
    static let strengthSwing = 0.3
    /// The pools at the bottom corners: how much deeper, and how wide, as a
    /// share of the bottom edge.
    static let cornerPoolDepth = 0.25
    static let cornerPoolWidth = 0.3
    /// How far up the sides the glow climbs, as a share of their height.
    static let leadingClimb = 0.85
    static let trailingClimb = 0.55
    /// By the time the glow has faded, the climb has sunk to this share.
    static let sunkClimb = 0.55
    /// The top edge catches less than the others.
    static let topDepth: CGFloat = 0.75
    static let topStrength = 0.8

    /// A slow wobble in -1...1: three sines of different lengths along the
    /// edge, drifting at different speeds and in different directions. The
    /// longest is under a turn to an edge and carries most of it, so an edge
    /// has a few large swells rather than a ripple.
    static func wobble(along position: Double, time: TimeInterval, phase: Double) -> Double {
        let first = sin(2 * .pi * (0.9 * position + 0.4 * time) + phase)
        let second = sin(2 * .pi * (2.1 * position - 0.6 * time) + phase * 2.3)
        let third = sin(2 * .pi * (4.3 * position + 0.9 * time) + phase * 4.1)
        return (first * 0.45 + second * 0.35 + third * 0.2)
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
            let strength = 0.85 + strengthSwing * wobble(along: position, time: time, phase: 1.7)
            return Strip(depth: CGFloat(max(depth, 0.3)), strength: min(max(strength, 0), 1))
        case .top:
            let wave = wobble(along: position, time: time, phase: 2.6)
            let depth = Double(topDepth) * (1 + depthSwing * wave)
            let strength = SuccessWave.glowOutlineShare * topStrength
                * (1 + strengthSwing * wobble(along: position, time: time, phase: 4.4))
            return Strip(depth: CGFloat(max(depth, 0.2)), strength: min(max(strength, 0), 1))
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
        let strength = (outline * 0.7 + (0.95 - outline * 0.7) * level)
            * (1 + strengthSwing * wobble(along: position, time: time, phase: phase + 1.3))
        return Strip(depth: CGFloat(max(depth, 0.2)), strength: min(max(strength, 0), 1))
    }
}

/// How the glow on the outline is put together so that it has no steps. It
/// is not drawn strip by strip: each edge is a few whole bands, every one a
/// fixed depth into the sheet and fading inwards, and what changes along the
/// edge is how much of each band is there, shaded continuously. A place where
/// the glow is 70 pt deep shows the bands on either side of 70 pt in their
/// shares, so depth, brightness and colour all vary smoothly along the edge
/// and across it. On top of them lie a shallow band of a hotter green on the
/// wall itself and, in the flash, a bright line.
enum SuccessWaveGlow {
    /// A colour of the glow, as plain numbers so that two can be mixed.
    struct Tint: Equatable {
        var red: Double
        var green: Double
        var blue: Double

        func mixed(with other: Tint, by share: Double) -> Tint {
            let share = min(max(share, 0), 1)
            return Tint(red: red + (other.red - red) * share,
                        green: green + (other.green - green) * share,
                        blue: blue + (other.blue - blue) * share)
        }

        var color: Color { Color(red: red, green: green, blue: blue) }
    }

    /// The depths of the bands, each about 1.6 times the one before.
    static let bandDepths: [CGFloat] = [18, 30, 48, 78, 126, 204, 330]
    /// An edge is sampled this often along its length; between two samples
    /// everything is shaded linearly.
    static let sampleSpacing: CGFloat = 8
    /// The hot band on the wall: its depth, and its strength as a share of
    /// the glow's own at that place.
    static let hotDepth: CGFloat = 26
    static let hotShare = 0.75
    /// How much the flash adds to the hot band and to the body of the glow.
    static let flashHeat = 1.0
    static let flashBody = 0.4
    /// The glow of each edge thins towards the sheet's corners, where two
    /// edges overlap, down to this share over this distance: soft corners.
    static let cornerShare = 0.55
    static let cornerDistance: CGFloat = 64
    /// The deepest band is turned this far towards the deep green; the
    /// shallower ones in proportion.
    static let deepShare = 0.7
    /// How a band fades from the wall (0) to its depth (1).
    static let falloff: [(location: CGFloat, share: Double)] = [
        (0, 1), (0.14, 0.76), (0.34, 0.48), (0.58, 0.22), (0.82, 0.06), (1, 0),
    ]

    /// How much of each band shows where the glow is `depth` deep: the two
    /// bands on either side of it, in proportion, adding up to 1. Shallower
    /// than the first band is the first alone, deeper than the last the last.
    static func bandShares(forDepth depth: CGFloat) -> [Double] {
        var shares = [Double](repeating: 0, count: bandDepths.count)
        guard let first = bandDepths.first, let last = bandDepths.last else { return shares }
        if depth <= first {
            shares[0] = 1
            return shares
        }
        if depth >= last {
            shares[shares.count - 1] = 1
            return shares
        }
        for index in 1..<bandDepths.count where depth <= bandDepths[index] {
            let lower = bandDepths[index - 1]
            let upper = Double((depth - lower) / (bandDepths[index] - lower))
            shares[index - 1] = 1 - upper
            shares[index] = upper
            break
        }
        return shares
    }

    /// How much of an edge's glow is left `along` it, on an edge `length`
    /// long: ``cornerShare`` at either end, all of it ``cornerDistance`` in.
    static func cornerSoftness(along: CGFloat, length: CGFloat) -> Double {
        let fromCorner = Double(min(max(min(along, length - along) / cornerDistance, 0), 1))
        let eased = fromCorner * fromCorner * (3 - 2 * fromCorner)
        return cornerShare + (1 - cornerShare) * eased
    }

    /// Where the body's green is between its two colours at `position`
    /// (0...1) along an edge, 0...1: a slow drift, different on each edge
    /// (`phase`) and moving with time.
    static func drift(along position: Double, time: TimeInterval, phase: Double) -> Double {
        let slow = sin(2 * .pi * (0.6 * position - 0.25 * time) + phase)
        let slower = sin(2 * .pi * (1.4 * position + 0.35 * time) + phase * 1.7)
        return min(max(0.5 + 0.35 * slow + 0.15 * slower, 0), 1)
    }

    /// The colour of band `index` where the body's green stands at `drift`.
    static func bandTint(_ index: Int, drift: Double, style: SuccessWave.Style) -> Tint {
        let body = style.glowBody.mixed(with: style.glowDrift, by: drift)
        guard bandDepths.count > 1 else { return body }
        return body.mixed(with: style.glowDeep, by: deepShare * Double(index) / Double(bandDepths.count - 1))
    }

    /// One place on an edge at one moment: what the bands are shaded from.
    struct Sample: Equatable {
        /// How deep the glow reaches there, in points.
        var depth: CGFloat
        /// How strong its body is, 0...1.
        var body: Double
        /// How strong the hot band is, 0...1.
        var hot: Double
        /// The bright line of the flash, 0...1.
        var line: Double
    }

    /// Puts together what ``SuccessWaveLanding`` says of a place (`strip`),
    /// what the collision has done there so far (`arrival`) and how near a
    /// corner it is. `fullDepth` is the edge's own depth.
    static func sample(strip: SuccessWaveLanding.Strip, arrival: SuccessWaveCollision.Arrival,
                       fullDepth: CGFloat, along: CGFloat, length: CGFloat) -> Sample {
        guard arrival.reveal > 0 else { return Sample(depth: 0, body: 0, hot: 0, line: 0) }
        let soft = cornerSoftness(along: along, length: length)
        let grown = SuccessWaveCollision.arrivalDepthShare
            + (1 - SuccessWaveCollision.arrivalDepthShare) * arrival.reveal
        let fromCorner = Double(min(max(min(along, length - along) / SuccessWaveCollision.lineCornerFade, 0), 1))
        return Sample(depth: fullDepth * strip.depth * CGFloat(grown),
                      body: min(strip.strength + flashBody * arrival.flash, 1) * arrival.reveal * soft,
                      hot: min(hotShare * strip.strength + flashHeat * arrival.flash, 1) * arrival.reveal * soft,
                      line: arrival.line * fromCorner * fromCorner * (3 - 2 * fromCorner))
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
    /// line. The front is traced direction by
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
    }

    /// One edge of the sheet as the glow is laid along it.
    fileprivate struct GlowEdge {
        var edge: SuccessWaveLanding.Edge
        /// The edge's length and the place of the impact along it.
        var length: CGFloat
        var foot: CGFloat
        /// How deep its glow is at full, and its own turn of the unevenness.
        var fullDepth: CGFloat
        var phase: Double
        /// Whether its places are counted from its far end (the sides, from the bottom up).
        var isCountedBackwards: Bool
        /// The point `along` the edge and `depth` into the sheet.
        var point: (_ along: CGFloat, _ depth: CGFloat) -> CGPoint

        func band(depth: CGFloat) -> CGRect {
            let near = point(0, 0)
            let far = point(length, depth)
            return CGRect(x: min(near.x, far.x), y: min(near.y, far.y),
                          width: abs(far.x - near.x), height: abs(far.y - near.y))
        }
    }

    /// The glow along the sheet's outline. A place on a wall lights when the
    /// front arrives there, so the glow starts at each wall's point of impact
    /// and runs along the wall (``SuccessWaveCollision``); how deep and how
    /// strong it is at each place and moment is ``SuccessWaveLanding``'s: an
    /// uneven, moving landing rather than an even band. It is drawn as whole
    /// bands shaded along the edge (``SuccessWaveGlow``), so nothing in it
    /// has a step. The bands of two edges overlap in the corners, where each
    /// is thinned. The system clips the sheet's corners, so the bands follow
    /// a plain rectangle.
    fileprivate static func drawGlow(_ frame: SuccessWave.Frame, sinceLeaving time: TimeInterval,
                                     style: SuccessWave.Style, scene: Scene, in context: GraphicsContext) {
        let size = scene.size
        guard frame.glowOpacity > 0, size.width > 0, size.height > 0 else { return }
        let edges = [
            GlowEdge(edge: .bottom, length: size.width, foot: scene.center.x,
                     fullDepth: SuccessWave.glowBottomHeight, phase: 0.9, isCountedBackwards: false,
                     point: { CGPoint(x: $0, y: size.height - $1) }),
            GlowEdge(edge: .top, length: size.width, foot: scene.center.x,
                     fullDepth: SuccessWave.glowWidth, phase: 2.1, isCountedBackwards: false,
                     point: { CGPoint(x: $0, y: $1) }),
            GlowEdge(edge: .leading, length: size.height, foot: scene.center.y,
                     fullDepth: SuccessWave.glowWidth, phase: 3.8, isCountedBackwards: true,
                     point: { CGPoint(x: $1, y: $0) }),
            GlowEdge(edge: .trailing, length: size.height, foot: scene.center.y,
                     fullDepth: SuccessWave.glowWidth, phase: 5.9, isCountedBackwards: true,
                     point: { CGPoint(x: size.width - $1, y: $0) }),
        ]
        for edge in edges {
            drawGlow(along: edge, frame: frame, sinceLeaving: time, style: style, scene: scene, in: context)
        }
    }

    fileprivate static func drawGlow(along edge: GlowEdge, frame: SuccessWave.Frame, sinceLeaving time: TimeInterval,
                                     style: SuccessWave.Style, scene: Scene, in context: GraphicsContext) {
        let strength = style.glowOpacity * frame.glowOpacity
        let fadeFraction = 1 - frame.glowOpacity
        let wall = scene.walls[edge.edge]
        let count = max(Int((edge.length / SuccessWaveGlow.sampleSpacing).rounded(.up)), 1) + 1
        let bands = SuccessWaveGlow.bandDepths.count

        var locations: [CGFloat] = []
        var hot: [Double] = []
        var line: [Double] = []
        var drifts: [Double] = []
        var shares = [[Double]](repeating: [], count: bands)
        var strongest = [Double](repeating: 0, count: bands)
        var hottest = 0.0
        var brightest = 0.0
        locations.reserveCapacity(count)
        for index in 0..<count {
            let location = CGFloat(index) / CGFloat(count - 1)
            let along = location * edge.length
            let place = Double(edge.isCountedBackwards ? 1 - location : location)
            let arrival = SuccessWaveCollision.arrival(
                on: wall, along: along - edge.foot, time: time, radius: frame.radius,
                unevenness: SuccessWaveLanding.wobble(along: place, time: 0, phase: edge.phase),
                startRadius: scene.startRadius, reach: scene.reach)
            let strip = SuccessWaveLanding.strip(on: edge.edge, at: place, time: time, fadeFraction: fadeFraction)
            let sample = SuccessWaveGlow.sample(strip: strip, arrival: arrival, fullDepth: edge.fullDepth,
                                                along: along, length: edge.length)
            locations.append(location)
            hot.append(sample.hot)
            line.append(sample.line)
            drifts.append(SuccessWaveGlow.drift(along: place, time: time, phase: edge.phase))
            hottest = max(hottest, sample.hot)
            brightest = max(brightest, sample.line)
            let bandShares = SuccessWaveGlow.bandShares(forDepth: sample.depth)
            for band in 0..<bands {
                let share = sample.body * bandShares[band]
                shares[band].append(share)
                strongest[band] = max(strongest[band], share)
            }
        }

        // One band: the colours along the edge, seen through the band's fade into the sheet.
        func fillBand(depth: CGFloat, stops: [Gradient.Stop]) {
            let rect = edge.band(depth: depth)
            guard rect.width > 0, rect.height > 0 else { return }
            var band = context
            let fade = Gradient(stops: SuccessWaveGlow.falloff.map {
                .init(color: .black.opacity($0.share), location: $0.location)
            })
            band.clipToLayer { layer in
                layer.fill(Path(rect), with: .linearGradient(fade, startPoint: edge.point(0, 0),
                                                             endPoint: edge.point(0, depth)))
            }
            band.fill(Path(rect), with: .linearGradient(Gradient(stops: stops), startPoint: edge.point(0, 0),
                                                        endPoint: edge.point(edge.length, 0)))
        }

        for band in 0..<bands where strongest[band] * strength > 0.004 {
            fillBand(depth: SuccessWaveGlow.bandDepths[band], stops: (0..<count).map { index in
                let tint = SuccessWaveGlow.bandTint(band, drift: drifts[index], style: style)
                return .init(color: tint.color.opacity(strength * shares[band][index]), location: locations[index])
            })
        }
        if hottest * strength > 0.004 {
            fillBand(depth: SuccessWaveGlow.hotDepth, stops: (0..<count).map { index in
                .init(color: style.glowHot.color.opacity(strength * hot[index]), location: locations[index])
            })
        }
        let lineStrength = style.coreOpacity * frame.glowOpacity
        if brightest * lineStrength > 0.02 {
            let onWall = Path(edge.band(depth: SuccessWaveCollision.lineWidth))
            let start = edge.point(0, 0)
            let end = edge.point(edge.length, 0)
            let lineTint = style.glowHot.mixed(with: .init(red: 1, green: 1, blue: 1), by: style.coreWhiteness)
            context.fill(onWall, with: .linearGradient(Gradient(stops: (0..<count).map { index in
                .init(color: lineTint.color.opacity(lineStrength * line[index]), location: locations[index])
            }), startPoint: start, endPoint: end))
        }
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
    /// A moment when the ring, the glow and the dots are all on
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
