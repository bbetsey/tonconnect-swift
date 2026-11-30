import Foundation

/// The 3D diamond's model data: upstream's nine files of little-endian 32-bit
/// floats (`assets/diamond`, read with the layout `scene.ts` expects), which
/// ship unchanged in `Resources/Diamond`.
struct DiamondModel {
    /// Triangles of the cut: position, normal and surface, four floats each.
    var vertices: [Float]
    /// Triangles of the main sparkle and of the small ones: contours and
    /// material, four floats each.
    var mainSparkle: [Float]
    var smallSparkles: [Float]
    /// The light's animation, `DiamondScene.frameSize` floats per frame.
    var frames: [Float]
    /// The planes of the optical hull, four floats each.
    var planes: [Float]
    /// Where the sparkles sit: a position and a normal, four floats each.
    var anchors: [Float]
    /// How wide the cut looks as it turns, 0...45° in half-degree steps.
    var widths: [Float]
    var facetProjection: [Float]
    /// The tilt of the view, the camera distance and the depth scale.
    var camera: [Float]

    static let fileNames = ["vertices", "main", "small", "frames", "planes",
                            "anchors", "widths", "facetProjection", "camera"]
    static let diamondVertexSize = 12
    static let sparkleVertexSize = 8

    enum LoadingError: Error, Equatable {
        case missingFile(String)
        case unexpectedData
    }

    var diamondVertexCount: Int { vertices.count / Self.diamondVertexSize }
    var mainSparkleVertexCount: Int { mainSparkle.count / Self.sparkleVertexSize }
    var smallSparklesVertexCount: Int { smallSparkles.count / Self.sparkleVertexSize }

    /// Reads the model out of the package's resources.
    static func load(bundle: Bundle = .module) throws -> DiamondModel {
        var files: [String: [Float]] = [:]
        for name in fileNames {
            guard let url = bundle.url(forResource: name, withExtension: "bin", subdirectory: "Diamond"),
                  let data = try? Data(contentsOf: url) else {
                throw LoadingError.missingFile(name)
            }
            files[name] = floats(data)
        }
        return try DiamondModel(files: files)
    }

    /// Checks the sizes `scene.ts` checks, and that the meshes hold whole vertices.
    init(files: [String: [Float]]) throws {
        func file(_ name: String) throws -> [Float] {
            guard let values = files[name] else { throw LoadingError.missingFile(name) }
            return values
        }
        vertices = try file("vertices")
        mainSparkle = try file("main")
        smallSparkles = try file("small")
        frames = try file("frames")
        planes = try file("planes")
        anchors = try file("anchors")
        widths = try file("widths")
        facetProjection = try file("facetProjection")
        camera = try file("camera")

        let isExpected = frames.count == (DiamondScene.frameCount + 1) * DiamondScene.frameSize
            && planes.count == DiamondScene.planeCount * 4
            && anchors.count == DiamondScene.sparkleAnchorCount * 2 * 4
            && widths.count == DiamondScene.widthSteps + 1
            && facetProjection.count == 4
            && camera.count == 3
            && !vertices.isEmpty && vertices.count % Self.diamondVertexSize == 0
            && !mainSparkle.isEmpty && mainSparkle.count % Self.sparkleVertexSize == 0
            && !smallSparkles.isEmpty && smallSparkles.count % Self.sparkleVertexSize == 0
        guard isExpected else { throw LoadingError.unexpectedData }
    }

    static func floats(_ data: Data) -> [Float] {
        let count = data.count / 4
        var values = [Float](repeating: 0, count: count)
        data.withUnsafeBytes { bytes in
            for index in 0..<count {
                let bits = bytes.loadUnaligned(fromByteOffset: index * 4, as: UInt32.self)
                values[index] = Float(bitPattern: UInt32(littleEndian: bits))
            }
        }
        return values
    }
}

/// What a frame of the 3D diamond is drawn with: upstream
/// `components/diamond/scene.ts` without its WebGL calls. Angles are in
/// radians, times in seconds of the scene clock.
struct DiamondScene {
    // MARK: - upstream's constants

    static let frameSize = 42
    static let framesPerSecond = 240.0
    /// The file holds one more frame, a copy of the first, so the last frame
    /// interpolates into it.
    static let frameCount = 1440
    static let sparkleShapeOffset = 36
    static let sparkleHaloScaleIndex = 40

    static let planeCount = 17
    static let refraction = 0.72
    /// The projection is fitted to a cut 0.9975 wide face on; a cut of another
    /// width is scaled to the same size.
    static let projectionScale = 1.52
    static let projectionBaseWidth = 0.9975
    static let projectionDepth = 6.0
    static let projectionCenterDepth = 0.5
    static let projectionShift = 0.12

    /// A squeeze keeps the width steady while the diamond turns; the table
    /// covers 0...45° in half-degree steps.
    static let widthSteps = 90
    static let widthStepsPerRadian = 360 / Double.pi
    static let widthDip = 0.035
    static let widthFadeStart = sin(0.25)
    static let widthFadeEnd = sin(0.96)

    /// The main sparkle sits on the side face facing the viewer the most, at
    /// one of the model's anchor points.
    static let faceCount = 4
    static let sparkleAnchorCount = 8
    static let smallSparkleCount = 7
    /// The main sparkle fades out when its facet turns away by more than this
    /// angle and while the diamond spins fast.
    static let facingAngle = Double.pi / 15
    static let calmSpeed = Double.pi * (2.0 / 15)
    static let calmStart = 0.06
    static let calmRange = 0.34
    static let minSpeed = 0.001
    static let initialSpeed = 0.596

    // MARK: - the uniforms' layout

    /// The floats the shaders read, in the order of `Uniforms` in
    /// `DiamondShaders`: three matrices, then four-float vectors.
    enum Slot {
        static let model = 0
        static let projection = 16
        static let inverseModel = 32
        static let parameters = 48
        static let viewport = 52
        static let sparkleShape = 56
        static let sparkleHalo = 60
        static let crownGradient = 64
        static let pavilionGradient = 68
        static let lightSweep = 72
        static let facetProjection = 76
        static let crownSweep = 80
        static let appearance = 104
        static let planes = 108
        static let anchors = 176
        static let count = 240
    }

    /// Where the frame's nine sweep vectors go, in the frame's order: the
    /// crown and pavilion gradients, the light sweep, then the six sweeps.
    static let sweepSlots = [Slot.crownGradient, Slot.pavilionGradient, Slot.lightSweep,
                             Slot.crownSweep, Slot.crownSweep + 4, Slot.crownSweep + 8,
                             Slot.crownSweep + 12, Slot.crownSweep + 16, Slot.crownSweep + 20]

    // MARK: - state

    private let frames: [Float]
    private let widths: [Double]
    private let cameraTilt: Double
    private let horizontalScale: Double
    private var uniforms: [Float]
    private var lastYaw: Double?
    private var lastTilt: Double?

    init(model: DiamondModel) {
        frames = model.frames
        widths = model.widths.map(Double.init)
        let camera = model.camera.map(Double.init)
        cameraTilt = camera[0]
        let projection = Self.projection(aspectRatio: 1, cameraDistance: camera[1],
                                         cameraScale: camera[2], faceOnWidth: widths[0])
        horizontalScale = projection[0]

        // Uniforms fixed by the model and the palette are set once. The palette
        // is the one the Android app passes for the large diamond, which keeps
        // the model's colours: `appearance` stays zero.
        var uniforms = [Float](repeating: 0, count: Slot.count)
        for (index, value) in projection.enumerated() {
            uniforms[Slot.projection + index] = Float(value)
        }
        for (index, value) in model.facetProjection.enumerated() {
            uniforms[Slot.facetProjection + index] = value
        }
        for (index, value) in model.planes.enumerated() {
            uniforms[Slot.planes + index] = value
        }
        for (index, value) in model.anchors.enumerated() {
            uniforms[Slot.anchors + index] = value
        }
        self.uniforms = uniforms
    }

    /// The uniforms of the frame at `time`, drawn `frameTime` after the last
    /// one into a square of `viewportSize` pixels.
    mutating func frameUniforms(time: Double, frameTime: Double, yaw: Double, pitch: Double,
                                viewportSize: Double) -> [Float] {
        let frame = Self.interpolatedFrame(frames, time: time)
        let tilt = pitch + cameraTilt
        let rotation = Self.modelMatrices(tilt: tilt, turn: yaw)
        let widthScale = Self.widthScale(yaw: yaw, tilt: tilt, widths: widths)
        let facing = Self.facingFace(yaw: yaw, pitch: pitch)

        var speed = Self.initialSpeed
        if let lastYaw, let lastTilt, frameTime > 0 {
            let turned = atan2(sin(yaw - lastYaw), cos(yaw - lastYaw))
            speed = hypot(turned, tilt - lastTilt) / frameTime
        }
        lastYaw = yaw
        lastTilt = tilt
        let visibility = Self.sparkleVisibility(maxFacing: facing.maxFacing, speed: speed)

        for index in 0..<16 {
            uniforms[Slot.model + index] = Float(rotation.model[index])
            uniforms[Slot.inverseModel + index] = Float(rotation.inverse[index])
        }
        uniforms[Slot.projection] = Float(horizontalScale * widthScale)
        set(Slot.parameters, Float(time), Float(Self.refraction), 1, 1)
        set(Slot.viewport, Float(viewportSize), Float(viewportSize), Float(Self.planeCount), 0)
        for index in 0..<4 {
            uniforms[Slot.sparkleShape + index] = frame[Self.sparkleShapeOffset + index]
        }
        set(Slot.sparkleHalo, frame[Self.sparkleHaloScaleIndex], Float(facing.anchor),
            Float(widthScale), Float(visibility))
        for (sweep, slot) in Self.sweepSlots.enumerated() {
            for index in 0..<4 {
                uniforms[slot + index] = frame[sweep * 4 + index]
            }
        }
        return uniforms
    }

    private mutating func set(_ slot: Int, _ x: Float, _ y: Float, _ z: Float, _ w: Float) {
        uniforms[slot] = x
        uniforms[slot + 1] = y
        uniforms[slot + 2] = z
        uniforms[slot + 3] = w
    }

    // MARK: - the math

    /// The light's frame at `time`, between the two recorded ones around it.
    static func interpolatedFrame(_ frames: [Float], time: Double) -> [Float] {
        let position = (time * framesPerSecond).truncatingRemainder(dividingBy: Double(frameCount))
        let index = Int(position.rounded(.down))
        let fraction = Float(position - Double(index))
        let offset = index * frameSize
        var frame = [Float](repeating: 0, count: frameSize)
        for item in 0..<frameSize {
            let from = frames[offset + item]
            let to = frames[offset + frameSize + item]
            frame[item] = from + (to - from) * fraction
        }
        return frame
    }

    /// The rotation that tilts and turns the model, and its inverse, both
    /// column by column. A pure rotation is orthogonal, so its inverse is its
    /// transpose.
    static func modelMatrices(tilt: Double, turn: Double) -> (model: [Double], inverse: [Double]) {
        let sinTilt = sin(tilt)
        let cosTilt = cos(tilt)
        let sinTurn = sin(turn)
        let cosTurn = cos(turn)
        let model = [
            cosTurn, sinTilt * sinTurn, -cosTilt * sinTurn, 0,
            0, cosTilt, sinTilt, 0,
            sinTurn, -sinTilt * cosTurn, cosTilt * cosTurn, 0,
            0, 0, 0, 1,
        ]
        let inverse = [
            cosTurn, 0, sinTurn, 0,
            sinTilt * sinTurn, cosTilt, -sinTilt * cosTurn, 0,
            -cosTilt * sinTurn, sinTilt, cosTilt * cosTurn, 0,
            0, 0, 0, 1,
        ]
        return (model, inverse)
    }

    /// The projection, column by column. It keeps depth in 0...1, as Metal
    /// expects; the first value is the horizontal scale.
    static func projection(aspectRatio: Double, cameraDistance: Double, cameraScale: Double,
                           faceOnWidth: Double) -> [Double] {
        let scale = max(1, 1 / aspectRatio) * projectionScale * (faceOnWidth / projectionBaseWidth)
        let depthScale = 1 / cameraScale
        let perspective = -depthScale / cameraDistance
        let shift = projectionShift / scale
        return [
            1 / (aspectRatio * scale), 0, 0, 0,
            0, 1 / scale, 0, 0,
            0, shift * perspective, -depthScale / projectionDepth, perspective,
            0, shift * depthScale, projectionCenterDepth * depthScale, depthScale,
        ]
    }

    /// The squeeze that keeps the diamond's width steady at this turn; it
    /// fades away as the diamond tilts.
    static func widthScale(yaw: Double, tilt: Double, widths: [Double]) -> Double {
        let quarterTurn = Double.pi / 2
        let angle = abs(yaw - (yaw / quarterTurn).rounded() * quarterTurn)
        let position = min(Double(widthSteps), angle * widthStepsPerRadian)
        let index = min(widthSteps - 1, Int(position.rounded(.down)))
        let width = interpolatedCubic(widths, index: index, t: position - Double(index))
        let dip = sin(2 * angle) * sin(2 * angle)
        let targetWidth = (1 - widthDip * dip) * widths[0]
        let tilted = (abs(sin(tilt)) - widthFadeStart) / (widthFadeEnd - widthFadeStart)
        let fade = smooth(min(1, max(0, tilted)))
        return 1 + (1 - fade) * (targetWidth / width - 1)
    }

    /// A Catmull-Rom spline through the table, with flat ends.
    static func interpolatedCubic(_ values: [Double], index: Int, t: Double) -> Double {
        let from = values[index]
        let to = values[index + 1]
        let fromSlope = index == 0 ? 0 : (to - values[index - 1]) / 2
        let toSlope = index + 2 >= values.count ? 0 : (values[index + 2] - from) / 2
        let cubic = (from - to) * 2 + fromSlope + toSlope
        let square = (to - from) * 3 - fromSlope * 2 - toSlope
        return ((cubic * t + square) * t + fromSlope) * t + from
    }

    /// The side face that faces the viewer the most: the angle of its anchor,
    /// and how squarely it faces (1 is face on).
    static func facingFace(yaw: Double, pitch: Double) -> (anchor: Double, maxFacing: Double) {
        var anchor = 0.0
        var maxFacing = -1.0
        for face in 0..<faceCount {
            let angle = Double(face) * 2 * Double.pi / Double(faceCount)
            let facing = cos(pitch) * cos(yaw + angle)
            if facing > maxFacing {
                maxFacing = facing
                anchor = angle
            }
        }
        return (anchor, maxFacing)
    }

    /// How much of the main sparkle shows: all of it face on and calm, none
    /// when its face has turned away or the diamond turns fast (radians per second).
    static func sparkleVisibility(maxFacing: Double, speed: Double) -> Double {
        let turnedAway = acos(min(1, max(-1, maxFacing))) / facingAngle
        let facingRatio = min(1, max(0, 1 - turnedAway))
        let calm = (calmSpeed / max(speed, minSpeed) - calmStart) / calmRange
        let calmRatio = min(1, max(0, calm))
        return smooth(calmRatio) * smooth(facingRatio)
    }

    static func smooth(_ x: Double) -> Double {
        x * x * (3 - 2 * x)
    }
}
