import Combine
import Foundation

/// Whether the 3D diamond may be shown at all. Once the device cannot keep up,
/// every 3D diamond gives way to its still image until the app is launched
/// again (upstream `performance.ts`, where it lasts until a reload).
@MainActor
final class DiamondAvailability: ObservableObject {
    static let shared = DiamondAvailability()

    @Published private(set) var isDegraded = false

    func markDegraded() {
        if !isDegraded { isDegraded = true }
    }
}

#if canImport(Metal)
import Metal

/// Everything the GPU needs to draw the diamond, made once and shared by every
/// diamond on screen: the compiled shaders and the model's meshes. Nothing in
/// it changes after `init`, so it is safe to hand between threads.
final class DiamondResources: @unchecked Sendable {
    /// WebGL's canvas is 8-bit, not colour managed, with a depth buffer and,
    /// by default, antialiased; these match it.
    static let colorPixelFormat = MTLPixelFormat.bgra8Unorm
    static let depthPixelFormat = MTLPixelFormat.depth32Float
    static let sampleCount = 4

    enum SetupError: Error {
        case noDevice
        case missingFunction(String)
        case noBuffer
    }

    let device: MTLDevice
    let commandQueue: MTLCommandQueue
    let model: DiamondModel
    private let diamondPipeline: MTLRenderPipelineState
    private let sparklePipeline: MTLRenderPipelineState
    private let diamondDepth: MTLDepthStencilState
    private let sparkleDepth: MTLDepthStencilState
    private let vertices: MTLBuffer
    private let mainSparkle: MTLBuffer
    private let smallSparkles: MTLBuffer

    /// Compiles the shaders and uploads the model. Takes a moment (the
    /// fragment shader is large), so call it off the main thread.
    init(device: MTLDevice, model: DiamondModel) throws {
        guard let commandQueue = device.makeCommandQueue() else { throw SetupError.noBuffer }
        self.device = device
        self.commandQueue = commandQueue
        self.model = model

        let library = try device.makeLibrary(source: DiamondShaders.source, options: nil)
        func function(_ name: String) throws -> MTLFunction {
            guard let function = library.makeFunction(name: name) else {
                throw SetupError.missingFunction(name)
            }
            return function
        }

        let diamond = MTLRenderPipelineDescriptor()
        diamond.vertexFunction = try function(DiamondShaders.diamondVertexFunction)
        diamond.fragmentFunction = try function(DiamondShaders.diamondFragmentFunction)
        diamond.colorAttachments[0].pixelFormat = Self.colorPixelFormat
        diamond.depthAttachmentPixelFormat = Self.depthPixelFormat
        diamond.rasterSampleCount = Self.sampleCount
        diamondPipeline = try device.makeRenderPipelineState(descriptor: diamond)

        // The sparkles are premultiplied and laid over the cut:
        // upstream's `blendFunc(ONE, ONE_MINUS_SRC_ALPHA)`.
        let sparkle = MTLRenderPipelineDescriptor()
        sparkle.vertexFunction = try function(DiamondShaders.sparkleVertexFunction)
        sparkle.fragmentFunction = try function(DiamondShaders.sparkleFragmentFunction)
        sparkle.depthAttachmentPixelFormat = Self.depthPixelFormat
        sparkle.rasterSampleCount = Self.sampleCount
        if let color = sparkle.colorAttachments[0] {
            color.pixelFormat = Self.colorPixelFormat
            color.isBlendingEnabled = true
            color.sourceRGBBlendFactor = .one
            color.sourceAlphaBlendFactor = .one
            color.destinationRGBBlendFactor = .oneMinusSourceAlpha
            color.destinationAlphaBlendFactor = .oneMinusSourceAlpha
        }
        sparklePipeline = try device.makeRenderPipelineState(descriptor: sparkle)

        let tested = MTLDepthStencilDescriptor()
        tested.depthCompareFunction = .lessEqual
        tested.isDepthWriteEnabled = true
        let untested = MTLDepthStencilDescriptor()
        untested.depthCompareFunction = .always
        untested.isDepthWriteEnabled = false
        guard let diamondDepth = device.makeDepthStencilState(descriptor: tested),
              let sparkleDepth = device.makeDepthStencilState(descriptor: untested) else {
            throw SetupError.noBuffer
        }
        self.diamondDepth = diamondDepth
        self.sparkleDepth = sparkleDepth

        func buffer(_ values: [Float]) throws -> MTLBuffer {
            let length = values.count * MemoryLayout<Float>.stride
            guard let buffer = device.makeBuffer(bytes: values, length: length, options: .storageModeShared) else {
                throw SetupError.noBuffer
            }
            return buffer
        }
        vertices = try buffer(model.vertices)
        mainSparkle = try buffer(model.mainSparkle)
        smallSparkles = try buffer(model.smallSparkles)
    }

    static func make() throws -> DiamondResources {
        guard let device = MTLCreateSystemDefaultDevice() else { throw SetupError.noDevice }
        return try DiamondResources(device: device, model: DiamondModel.load())
    }

    /// Draws one frame into a pass whose attachments have this class's formats
    /// and sample count: the cut, then the main sparkle and the small ones.
    func encode(uniforms: [Float], into encoder: MTLRenderCommandEncoder) {
        let length = uniforms.count * MemoryLayout<Float>.stride
        uniforms.withUnsafeBytes { bytes in
            guard let base = bytes.baseAddress else { return }
            encoder.setVertexBytes(base, length: length, index: 1)
            encoder.setFragmentBytes(base, length: length, index: 1)
        }

        encoder.setRenderPipelineState(diamondPipeline)
        encoder.setDepthStencilState(diamondDepth)
        encoder.setFrontFacing(.counterClockwise)
        encoder.setCullMode(.back)
        encoder.setVertexBuffer(vertices, offset: 0, index: 0)
        encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: model.diamondVertexCount)

        encoder.setRenderPipelineState(sparklePipeline)
        encoder.setDepthStencilState(sparkleDepth)
        encoder.setCullMode(.none)
        encoder.setVertexBuffer(mainSparkle, offset: 0, index: 0)
        encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: model.mainSparkleVertexCount,
                               instanceCount: 1, baseInstance: 0)
        // The small sparkles are the anchors after the main one.
        encoder.setVertexBuffer(smallSparkles, offset: 0, index: 0)
        encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: model.smallSparklesVertexCount,
                               instanceCount: DiamondScene.smallSparkleCount, baseInstance: 1)
    }
}

/// Makes the shared ``DiamondResources`` once, off the main thread. A failure
/// is not kept: the next diamond tries again, as upstream's does.
@MainActor
enum DiamondResourcesLoader {
    private static var loaded: DiamondResources?
    private static var waiting: [(DiamondResources?) -> Void] = []

    /// Whether a diamond shown now has its model at once.
    static var isLoaded: Bool { loaded != nil }

    static func load(_ completion: @escaping (DiamondResources?) -> Void) {
        if let loaded {
            completion(loaded)
            return
        }
        waiting.append(completion)
        guard waiting.count == 1 else { return }
        Task.detached(priority: .userInitiated) {
            let resources = try? DiamondResources.make()
            await MainActor.run { finish(resources) }
        }
    }

    private static func finish(_ resources: DiamondResources?) {
        loaded = resources
        let callbacks = waiting
        waiting = []
        for callback in callbacks {
            callback(resources)
        }
    }
}
#endif

#if canImport(UIKit) && canImport(MetalKit)
import MetalKit
import SwiftUI
import UIKit
import UIKit.UIGestureRecognizerSubclass

/// The 3D diamond in a SwiftUI layout, `size` points square. It draws only
/// while it is in a window of an app in the foreground.
struct DiamondModelView: UIViewRepresentable {
    var size: CGFloat
    var pressScale: CGFloat
    /// The model has drawn for the first time.
    var onFirstFrame: () -> Void
    /// The model cannot be shown; the still stays in its place.
    var onError: () -> Void

    func makeUIView(context: Context) -> DiamondModelUIView {
        let view = DiamondModelUIView(pressScale: pressScale)
        view.onFirstFrame = onFirstFrame
        view.onError = onError
        view.start()
        return view
    }

    func updateUIView(_ view: DiamondModelUIView, context: Context) {
        view.onFirstFrame = onFirstFrame
        view.onError = onError
        view.pressScale = pressScale
    }

    static func dismantleUIView(_ view: DiamondModelUIView, coordinator: ()) {
        view.stop()
    }
}

/// Holds the Metal view, runs the diamond's motion frame by frame and feeds it
/// the touches. The Metal view is a subview so that it can swell past this
/// view's bounds while pressed, over whatever is around it.
final class DiamondModelUIView: UIView {
    var onFirstFrame: (() -> Void)?
    var onError: (() -> Void)?
    var pressScale: CGFloat {
        didSet {
            if pressScale != oldValue { motion.attach(pressScale: Double(pressScale)) }
        }
    }

    private var metalView: DiamondMetalView?
    private var resources: DiamondResources?
    private var scene: DiamondScene?
    private var motion: DiamondMotion
    private var watchdog = DiamondFrameWatchdog()
    private var lastFrameTime: Double?
    private var isInBackground = false
    private var isStopped = false
    private var hasLeftWindow = false

    init(pressScale: CGFloat) {
        self.pressScale = pressScale
        motion = DiamondMotion(pressScale: Double(pressScale))
        super.init(frame: .zero)
        isAccessibilityElement = false
        accessibilityElementsHidden = true
        backgroundColor = .clear

        let recognizer = DiamondTouchRecognizer(target: nil, action: nil)
        recognizer.onDown = { [weak self] point, time in
            self?.motion.touchDown(x: Double(point.x), y: Double(point.y), at: time)
        }
        recognizer.onMove = { [weak self] point, time in
            self?.motion.touchMove(x: Double(point.x), y: Double(point.y), at: time)
        }
        recognizer.onUp = { [weak self] point, time, cancelled in
            self?.motion.touchUp(x: Double(point.x), y: Double(point.y), at: time, cancelled: cancelled)
        }
        addGestureRecognizer(recognizer)

        let center = NotificationCenter.default
        center.addObserver(self, selector: #selector(didEnterBackground),
                           name: UIApplication.didEnterBackgroundNotification, object: nil)
        center.addObserver(self, selector: #selector(willEnterForeground),
                           name: UIApplication.willEnterForegroundNotification, object: nil)
        center.addObserver(self, selector: #selector(willResignActive),
                           name: UIApplication.willResignActiveNotification, object: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not used")
    }

    /// Whether frames are being drawn now.
    var isDrawing: Bool { metalView?.isPaused == false }

    /// Asks for the shared model and shaders; the first frame follows once
    /// they are ready and the view is in a window.
    func start() {
        DiamondResourcesLoader.load { [weak self] resources in
            guard let self, !self.isStopped else { return }
            guard let resources else {
                self.onError?()
                return
            }
            self.attach(resources)
        }
    }

    /// The view is going away: stops the frames and lets go of the Metal view.
    func stop() {
        isStopped = true
        metalView?.isPaused = true
        metalView?.onDraw = nil
        metalView?.removeFromSuperview()
        metalView = nil
        resources = nil
        scene = nil
    }

    private func attach(_ resources: DiamondResources) {
        self.resources = resources
        scene = DiamondScene(model: resources.model)

        let view = DiamondMetalView(frame: bounds, device: resources.device)
        view.colorPixelFormat = DiamondResources.colorPixelFormat
        view.depthStencilPixelFormat = DiamondResources.depthPixelFormat
        view.sampleCount = DiamondResources.sampleCount
        view.clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0)
        view.clearDepth = 1
        view.isOpaque = false
        view.backgroundColor = .clear
        view.isUserInteractionEnabled = false
        view.enableSetNeedsDisplay = false
        // Upstream skips every other frame of a 120 Hz screen, which halves the GPU work.
        view.preferredFramesPerSecond = 60
        view.autoResizeDrawable = false
        view.isPaused = true
        view.onDraw = { [weak self] in self?.drawFrame() }
        addSubview(view)
        metalView = view
        updatePlayback()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        guard let metalView else { return }
        // `frame` is undefined under a transform; the bounds and the centre are not.
        metalView.bounds = CGRect(origin: .zero, size: bounds.size)
        metalView.center = CGPoint(x: bounds.midX, y: bounds.midY)
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        if window == nil {
            hasLeftWindow = true
        } else if hasLeftWindow {
            // Shown again, it gets the opening's spin again.
            hasLeftWindow = false
            motion.attach(pressScale: Double(pressScale))
        }
        updatePlayback()
    }

    @objc private func didEnterBackground() {
        isInBackground = true
        updatePlayback()
    }

    @objc private func willEnterForeground() {
        isInBackground = false
        updatePlayback()
    }

    @objc private func willResignActive() {
        motion.interactionLost()
    }

    /// Stopping keeps the scene clock from counting the time away.
    private func updatePlayback() {
        guard let metalView else { return }
        if window != nil && !isInBackground && !isStopped {
            guard metalView.isPaused else { return }
            lastFrameTime = nil
            watchdog.reset()
            metalView.isPaused = false
        } else {
            motion.interactionLost()
            metalView.isPaused = true
        }
    }

    private func drawFrame() {
        guard let metalView, let resources, scene != nil, bounds.width > 0 else { return }

        let now = CACurrentMediaTime()
        if watchdog.track(now: now) != nil {
            // Too slow for these shaders: the still takes over everywhere.
            DiamondAvailability.shared.markDegraded()
            return
        }

        let frameTime = DiamondMotion.frameTime(now: now, lastFrameTime: lastFrameTime)
        lastFrameTime = now
        motion.advance(frameTime: frameTime)

        let scale = CGFloat(motion.scale)
        metalView.transform = scale == 1 ? .identity : CGAffineTransform(scaleX: scale, y: scale)

        // The drawing buffer grows with the diamond, so it stays sharp.
        let pixelRatio = window?.screen.scale ?? traitCollection.displayScale
        let grown = motion.isGrown ? pressScale : 1
        let side = (bounds.width * pixelRatio * grown).rounded()
        let drawableSize = CGSize(width: side, height: side)
        if metalView.drawableSize != drawableSize {
            metalView.drawableSize = drawableSize
        }

        guard let descriptor = metalView.currentRenderPassDescriptor,
              let drawable = metalView.currentDrawable,
              let commands = resources.commandQueue.makeCommandBuffer(),
              let encoder = commands.makeRenderCommandEncoder(descriptor: descriptor) else { return }

        let uniforms = scene?.frameUniforms(time: motion.time, frameTime: frameTime,
                                            yaw: motion.yaw * .pi / 180, pitch: motion.pitch * .pi / 180,
                                            viewportSize: Double(side)) ?? []
        resources.encode(uniforms: uniforms, into: encoder)
        encoder.endEncoding()
        commands.present(drawable)
        commands.commit()

        if !motion.hasDrawn {
            motion.markFirstFrameDrawn()
            onFirstFrame?()
        }
    }
}

/// An `MTKView` that hands each frame to a closure. Overriding `draw(_:)` is
/// MetalKit's other way to draw, and keeps this off `MTKViewDelegate`.
final class DiamondMetalView: MTKView {
    var onDraw: (() -> Void)?

    override func draw(_ rect: CGRect) {
        onDraw?()
    }
}

/// Takes the first finger on the diamond from the moment it comes down, and
/// keeps the sheet and the lists around it from reading the same drag as a
/// swipe (upstream's `touch-action: none`).
private final class DiamondTouchRecognizer: UIGestureRecognizer {
    var onDown: ((CGPoint, TimeInterval) -> Void)?
    var onMove: ((CGPoint, TimeInterval) -> Void)?
    var onUp: ((CGPoint, TimeInterval, Bool) -> Void)?

    private weak var tracked: UITouch?

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
        for touch in touches {
            if tracked == nil {
                tracked = touch
                state = .began
                // Screen coordinates, which do not shrink as the diamond swells.
                onDown?(touch.location(in: nil), touch.timestamp)
            } else {
                ignore(touch, for: event)
            }
        }
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent) {
        guard let touch = tracked, touches.contains(touch) else { return }
        state = .changed
        onMove?(touch.location(in: nil), touch.timestamp)
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent) {
        guard let touch = tracked, touches.contains(touch) else { return }
        state = .ended
        onUp?(touch.location(in: nil), touch.timestamp, false)
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent) {
        guard let touch = tracked, touches.contains(touch) else { return }
        state = .cancelled
        onUp?(touch.location(in: nil), touch.timestamp, true)
    }

    override func reset() {
        tracked = nil
    }

    override func canBePrevented(by preventingGestureRecognizer: UIGestureRecognizer) -> Bool {
        false
    }

    override func shouldBeRequiredToFail(by otherGestureRecognizer: UIGestureRecognizer) -> Bool {
        true
    }
}
#endif
