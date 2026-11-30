import Foundation

/// How the 3D diamond moves: upstream `components/diamond/renderer.ts`
/// (@tonconnect/ui 6.0.0) without its canvas. It turns slowly on its own and
/// three times when tapped. A finger turns it every way: round and round, and
/// up and down with growing resistance; let go, it keeps the turn, carries on
/// at the drag's speed or spins away after a flick, and tips back level. It
/// swells while pressed, and each time it is shown the opening gives it a spin.
///
/// Angles are in degrees, distances in points, and durations in seconds of the
/// scene clock, which stops while nothing is drawn, so the diamond goes on from
/// the same angle instead of jumping ahead. Touch times are seconds of any
/// steady clock. Upstream's mouse hover (twice the speed, half the swell) has
/// no counterpart on a touch screen and is left out.
struct DiamondMotion {
    // MARK: - upstream's constants

    /// Seconds the still takes to fade out over the first frame. The diamond
    /// stays put under it until then, so the two match.
    static let stillFadeDuration = 0.2

    static let tapTurnDuration = 1.8
    static let tapTurns = 3.0
    static let maxTapDuration = 0.25
    static let growSpringStep = 1.0 / 120
    static let growSpringStiffness = 196.0
    static let growSpringDampingRatio = 0.42
    static let growSpringFrequency = 14.0
    static let growSpringThreshold = 0.0001

    static let fullTurn = 360.0
    /// Seconds one turn of its own takes (upstream `TURN_DURATION`, `scene.ts`).
    static let turnDuration = 10.54
    /// Degrees per second of its own turning.
    static let idleSpeed = fullTurn / turnDuration
    /// Each time the diamond is shown the opening gives it a kick: a short push
    /// speeds it up to this many times its usual speed, and friction then slows
    /// it back down.
    static let spinKick = 22.0
    /// Seconds for the push and the friction each to fade to about a third.
    static let spinKickPush = 0.12
    static let spinKickFriction = 0.65
    /// When the push is spent and the speed peaks.
    static var spinKickPeakTime: Double {
        let ratio = spinKickPush * spinKickFriction / (spinKickFriction - spinKickPush)
        return ratio * log(spinKickFriction / spinKickPush)
    }
    static let touchSlop = 8.0

    /// A drag across this distance turns the diamond half way round.
    static let dragHalfTurnDistance = 220.0
    static let dragSpeed = fullTurn / 2 / dragHalfTurnDistance
    /// It tilts up and down with growing resistance, never quite this far.
    static let pitchLimit = 63.0
    /// The angles follow the finger through a spring, so the diamond moves
    /// with a little weight.
    static let followSpringStiffness = (3 * 2 * Double.pi) * (3 * 2 * Double.pi)
    static let followSpringDamping = 2 * 0.8 * 3 * 2 * Double.pi
    static let motionStep = 1.0 / 120
    /// Let go while moving, it carries on at the drag's speed and slows down.
    static let maxDragVelocity = 286.0
    static let dragMomentumWindow = 0.12
    static let dragMomentumDecayRate = 4.2
    /// A flick faster than this sets it spinning, two turns or so before it
    /// slows to its own pace.
    static let flingMinSpeed = 600.0
    static let flingSampleWindow = 0.08
    static let flingSpeed = 1117.0
    static let flingDecay = 0.7
    static let minSpinVelocity = 0.1
    /// After a drag its own turning comes back gradually.
    static let idleResumeDuration = 0.75

    static let defaultFrameTime = 1.0 / 60
    static let maxFrameTime = 0.1

    /// A wheel given a soft shove: its extra speed rises while the push lasts,
    /// then glides back to nothing under friction, with no visible start or end.
    static func kickShape(_ elapsed: Double) -> Double {
        exp(-elapsed / spinKickFriction) - exp(-elapsed / spinKickPush)
    }

    /// Seconds the scene clock moves on for a frame drawn at `now`. Capped, so
    /// after a stall the diamond moves on by one short step instead of jumping.
    static func frameTime(now: Double, lastFrameTime: Double?) -> Double {
        guard let lastFrameTime else { return defaultFrameTime }
        return min(maxFrameTime, now - lastFrameTime)
    }

    // MARK: - state

    /// How much the diamond grows while it is pressed.
    private(set) var pressScale: Double
    /// The scene clock.
    private(set) var time = 0.0
    private(set) var hasDrawn = false

    /// The angles drawn; they follow the target ones through a spring.
    private(set) var yaw = 0.0
    private(set) var pitch = 0.0
    private(set) var targetYaw = 0.0
    private(set) var targetPitch = 0.0
    /// The pitch the drag asks for, before the resistance near the limit.
    private var rawPitch = 0.0
    private var yawSpringVelocity = 0.0
    private var pitchSpringVelocity = 0.0
    /// Degrees per second the drag was moving at, and of a flick's spin.
    private(set) var yawVelocity = 0.0
    private(set) var spinVelocity = 0.0
    private var timeSinceRelease = DiamondMotion.idleResumeDuration
    private var lastDragAt = 0.0
    private var dragSamples: [(x: Double, at: Double)] = []
    /// A tap's turns; the rest of the motion runs on the springs.
    private var tapTurn: TapTurn?
    private var interruptedTurnVelocity: Double?
    /// Unset once the diamond may turn on its own.
    private var idleStart: Double?
    /// When the opening's spin started; unset before the first frame.
    private var kickStart: Double?
    private(set) var isPressed = false
    private var pressStartedAt = 0.0
    private var isDragging = false
    /// The scale the spring has reached; see ``scale`` for the one to draw at.
    private(set) var grow = 1.0
    private var growVelocity = 0.0
    private var startX = 0.0
    private var startY = 0.0
    private var lastX = 0.0
    private var lastY = 0.0

    init(pressScale: Double) {
        self.pressScale = pressScale
    }

    /// Whether a tap's turns are under way.
    var isTurningOnTap: Bool { tapTurn != nil }

    /// The scale to draw the diamond at. The spring overshoots; the diamond
    /// never grows past its pressed size.
    var scale: Double { grow == 1 ? 1 : min(pressScale, grow) }

    /// Whether the drawing buffer is the pressed size, so the grown diamond
    /// stays sharp.
    var isGrown: Bool { isPressed || grow != 1 }

    // MARK: - frames

    /// Moves the scene clock on by `frameTime` and everything with it. Call
    /// before drawing a frame.
    mutating func advance(frameTime: Double) {
        time += frameTime
        if let start = idleStart, time >= start {
            idleStart = nil
        }
        if tapTurn != nil {
            updateTapTurn()
        } else {
            updateMotion(frameTime: frameTime)
        }
        updateGrow(frameTime: frameTime)
    }

    /// Call once the model has drawn for the first time. The diamond stays put
    /// until the still over it has faded out, then gets the opening's spin.
    mutating func markFirstFrameDrawn() {
        guard !hasDrawn else { return }
        hasDrawn = true
        idleStart = time + Self.stillFadeDuration
        kickStart = idleStart
    }

    /// The diamond is shown again: it lets go of a press it was left with and
    /// gets the opening's spin again (upstream `attach`).
    mutating func attach(pressScale: Double) {
        self.pressScale = pressScale
        isPressed = false
        grow = 1
        growVelocity = 0
        if tapTurn == nil {
            settle()
            targetPitch = 0
            timeSinceRelease = Self.idleResumeDuration
        }
        kickStart = hasDrawn ? time : nil
    }

    /// How many times faster than usual the opening's spin turns it now.
    var kickBoost: Double {
        guard let kickStart, time >= kickStart else { return 1 }
        let shape = Self.kickShape(time - kickStart)
        return 1 + (Self.spinKick - 1) * shape / Self.kickShape(Self.spinKickPeakTime)
    }

    private mutating func updateTapTurn() {
        guard let turn = tapTurn else { return }
        let progress = max(0, time - turn.startTime) / Self.tapTurnDuration
        yaw = turn.yaw(at: min(progress, 1))
        pitch = 0
        if progress >= 1 {
            tapTurn = nil
            // The turns end at rest, and its own turning takes over at full speed.
            settle()
            timeSinceRelease = Self.idleResumeDuration
        }
    }

    /// A damped spring, stepped at a fixed rate so it moves the same on any screen.
    private mutating func updateGrow(frameTime: Double) {
        let target = isPressed ? pressScale : 1
        if grow == target && growVelocity == 0 { return }

        let damping = 2 * Self.growSpringDampingRatio * Self.growSpringFrequency
        var remaining = frameTime
        while remaining > 0 {
            let step = min(remaining, Self.growSpringStep)
            let pull = (target - grow) * Self.growSpringStiffness
            growVelocity += (pull - damping * growVelocity) * step
            grow += growVelocity * step
            remaining -= step
        }

        if abs(grow - target) < Self.growSpringThreshold && abs(growVelocity) < Self.growSpringThreshold {
            grow = target
            growVelocity = 0
        }
    }

    /// Its own turning, a drag's carry and a flick's spin, with the drawn
    /// angles following the target ones through springs; stepped at a fixed
    /// rate so it moves the same on any screen.
    private mutating func updateMotion(frameTime: Double) {
        let ownSpeed = hasDrawn && idleStart == nil ? Self.idleSpeed * kickBoost : 0

        var remaining = frameTime
        while remaining > 0 {
            let step = min(remaining, Self.motionStep)
            remaining -= step

            if !isPressed {
                timeSinceRelease += step

                let decay = exp(-Self.dragMomentumDecayRate * step)
                targetYaw += yawVelocity * (1 - decay) / Self.dragMomentumDecayRate
                yawVelocity *= decay

                let fade = exp(-step / Self.flingDecay)
                let spin = spinVelocity * Self.flingDecay * (1 - fade)
                let fadedSpin = spinVelocity * fade
                spinVelocity = abs(fadedSpin) < Self.minSpinVelocity ? 0 : fadedSpin

                let resumed = min(timeSinceRelease / Self.idleResumeDuration, 1)
                let own = ownSpeed * step * resumed
                targetYaw += spin + own
                yaw += spin + own
                targetPitch = 0
            }

            let yawPull = (targetYaw - yaw) * Self.followSpringStiffness
            yawSpringVelocity += (yawPull - Self.followSpringDamping * yawSpringVelocity) * step
            let pitchPull = (targetPitch - pitch) * Self.followSpringStiffness
            pitchSpringVelocity += (pitchPull - Self.followSpringDamping * pitchSpringVelocity) * step
            yaw += yawSpringVelocity * step
            pitch += pitchSpringVelocity * step
        }

        // Whole turns are dropped, so the angles stay small however long it turns.
        let turns = (yaw / Self.fullTurn).rounded(.towardZero) * Self.fullTurn
        yaw -= turns
        targetYaw -= turns
    }

    /// Holds the diamond where it is, so the springs start from rest.
    private mutating func settle() {
        targetYaw = yaw
        targetPitch = pitch
        yawSpringVelocity = 0
        pitchSpringVelocity = 0
        yawVelocity = 0
        spinVelocity = 0
    }

    // MARK: - touches

    /// A finger comes down at (`x`, `y`) in screen coordinates, which do not
    /// shrink as the diamond swells.
    mutating func touchDown(x: Double, y: Double, at now: Double) {
        guard !isPressed else { return }

        isPressed = true
        pressStartedAt = now
        isDragging = false
        if let turn = tapTurn {
            let progress = max(0, time - turn.startTime) / Self.tapTurnDuration
            interruptedTurnVelocity = turn.velocity(at: min(1, progress))
        } else {
            interruptedTurnVelocity = nil
        }
        tapTurn = nil
        // Caught, it stops where it is; a tilt it still has is picked up where
        // the resistance left it.
        settle()
        let offset = min(Self.pitchLimit - 0.01, max(-Self.pitchLimit + 0.01, pitch))
        rawPitch = offset / (1 - abs(offset) / Self.pitchLimit)
        lastDragAt = now
        dragSamples = [(x: x, at: now)]
        startX = x
        lastX = x
        startY = y
        lastY = y
    }

    mutating func touchMove(x: Double, y: Double, at now: Double) {
        guard isPressed else { return }

        if !isDragging && hypot(x - startX, y - startY) > Self.touchSlop {
            isDragging = true
        }

        let deltaYaw = (x - lastX) * Self.dragSpeed
        targetYaw += deltaYaw
        rawPitch += (y - lastY) * Self.dragSpeed
        targetPitch = rawPitch / (1 + abs(rawPitch) / Self.pitchLimit)

        let interval = min(0.1, max(1.0 / 240, now - lastDragAt))
        yawVelocity = min(Self.maxDragVelocity, max(-Self.maxDragVelocity, deltaYaw / interval))
        lastDragAt = now

        dragSamples.append((x: x, at: now))
        while dragSamples.count > 2, dragSamples[0].at < now - Self.flingSampleWindow {
            dragSamples.removeFirst()
        }

        lastX = x
        lastY = y
    }

    /// The finger lifts at (`x`, `y`); `cancelled` when the system took the
    /// touch away, which is never a tap and keeps no speed.
    mutating func touchUp(x: Double, y: Double, at now: Double, cancelled: Bool = false) {
        guard isPressed else { return }

        isPressed = false
        timeSinceRelease = 0

        let moved = hypot(x - startX, y - startY)
        let isTap = !isDragging && !cancelled && moved <= Self.touchSlop
            && now - pressStartedAt <= Self.maxTapDuration
        if isTap {
            turnOnTap()
            return
        }

        interruptedTurnVelocity = nil

        // Held still before letting go, it keeps no speed.
        if cancelled || now - lastDragAt > Self.dragMomentumWindow {
            yawVelocity = 0
            return
        }

        guard let sample = dragSamples.first else { return }
        let flickSpeed = (x - sample.x) / max(now - sample.at, 1.0 / 240)
        if abs(flickSpeed) > Self.flingMinSpeed {
            targetYaw = yaw
            yawSpringVelocity = 0
            yawVelocity = 0
            spinVelocity = (flickSpeed < 0 ? -1 : 1) * Self.flingSpeed
        }
    }

    /// The diamond stops being drawn or the app steps back while it is held:
    /// it is let go where it is.
    mutating func interactionLost() {
        guard isPressed else { return }

        isPressed = false
        interruptedTurnVelocity = nil
        timeSinceRelease = 0
        settle()
    }

    /// Three turns that start at the speed of a turn the tap cut short, so taps
    /// in a row keep it spinning.
    private mutating func turnOnTap() {
        let distance = Self.fullTurn * Self.tapTurns
        let startVelocity = interruptedTurnVelocity ?? 3 * distance / Self.tapTurnDuration
        interruptedTurnVelocity = nil
        pitch = 0
        tapTurn = TapTurn(startTime: time, fromYaw: yaw, distance: distance,
                          tangent: startVelocity * Self.tapTurnDuration)
    }

    /// A tap's turns: a cubic from `fromYaw` to `distance` further on that
    /// starts with the slope `tangent` and ends at rest.
    struct TapTurn {
        var startTime: Double
        var fromYaw: Double
        var distance: Double
        var tangent: Double

        func yaw(at progress: Double) -> Double {
            let eased = distance * progress * progress * (3 - 2 * progress)
            let lead = tangent * progress * (1 - progress) * (1 - progress)
            return fromYaw + eased + lead
        }

        /// Degrees per second at a point of the turns, so a turn cut short
        /// hands its speed on.
        func velocity(at progress: Double) -> Double {
            let eased = 6 * distance * progress * (1 - progress)
            let lead = tangent * (3 * progress * progress - 4 * progress + 1)
            return (eased + lead) / DiamondMotion.tapTurnDuration
        }
    }
}

/// Watches the intervals between frames (upstream `performance.ts`): they grow
/// when the GPU or the main thread cannot keep up, whatever the cause. Times
/// are in seconds.
struct DiamondFrameWatchdog {
    static let warmUpDuration = 1.0
    static let windowDuration = 2.0
    /// Below 20 frames per second.
    static let maxMedianFrameInterval = 0.05
    /// A longer gap is a pause the renderer was not told about.
    static let maxFrameInterval = 1.0

    private var lastTime: Double?
    private var windowStart = 0.0
    private var intervals: [Double] = []

    mutating func reset() {
        lastTime = nil
        intervals = []
    }

    /// Takes the time of a frame. Returns the median interval of the window
    /// that just closed when it shows the device cannot keep up.
    mutating func track(now: Double) -> Double? {
        guard let last = lastTime, now - last <= Self.maxFrameInterval else {
            lastTime = now
            windowStart = now + Self.warmUpDuration
            intervals = []
            return nil
        }

        let interval = now - last
        lastTime = now
        if now < windowStart { return nil }

        intervals.append(interval)
        if now - windowStart < Self.windowDuration { return nil }

        let median = intervals.sorted()[intervals.count / 2]
        intervals = []
        windowStart = now
        return median > Self.maxMedianFrameInterval ? median : nil
    }
}
