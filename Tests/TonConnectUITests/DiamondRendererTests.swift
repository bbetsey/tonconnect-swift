#if canImport(Metal)
import Foundation
import Metal
import Testing
@testable import TonConnectUI

/// The Metal side of the 3D diamond: the shaders compile from their source and
/// a frame drawn off screen shows a diamond. They need a GPU, so they are
/// skipped where the machine has none.
struct DiamondRendererTests {

    static var hasGPU: Bool { MTLCreateSystemDefaultDevice() != nil }

    /// Draws one frame into a square of `side` pixels and returns its BGRA
    /// bytes, premultiplied, row by row from the top.
    static func drawFrame(side: Int, time: Double = 0, yaw: Double = 0, pitch: Double = 0) throws -> [UInt8] {
        let resources = try DiamondResources.make()
        let device = resources.device
        var scene = DiamondScene(model: resources.model)
        let uniforms = scene.frameUniforms(time: time, frameTime: 0, yaw: yaw, pitch: pitch,
                                           viewportSize: Double(side))

        func texture(_ format: MTLPixelFormat, samples: Int) throws -> MTLTexture {
            let descriptor = MTLTextureDescriptor.texture2DDescriptor(
                pixelFormat: format, width: side, height: side, mipmapped: false)
            descriptor.usage = .renderTarget
            descriptor.storageMode = .private
            if samples > 1 {
                descriptor.textureType = .type2DMultisample
                descriptor.sampleCount = samples
            }
            return try #require(device.makeTexture(descriptor: descriptor))
        }
        let samples = DiamondResources.sampleCount
        let resolved = try texture(DiamondResources.colorPixelFormat, samples: 1)
        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = try texture(DiamondResources.colorPixelFormat, samples: samples)
        pass.colorAttachments[0].resolveTexture = resolved
        pass.colorAttachments[0].loadAction = .clear
        pass.colorAttachments[0].clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0)
        pass.colorAttachments[0].storeAction = .multisampleResolve
        pass.depthAttachment.texture = try texture(DiamondResources.depthPixelFormat, samples: samples)
        pass.depthAttachment.loadAction = .clear
        pass.depthAttachment.clearDepth = 1
        pass.depthAttachment.storeAction = .dontCare

        let bytesPerRow = side * 4
        let pixels = try #require(device.makeBuffer(length: bytesPerRow * side, options: .storageModeShared))
        let commands = try #require(resources.commandQueue.makeCommandBuffer())
        let encoder = try #require(commands.makeRenderCommandEncoder(descriptor: pass))
        resources.encode(uniforms: uniforms, into: encoder)
        encoder.endEncoding()
        let blit = try #require(commands.makeBlitCommandEncoder())
        blit.copy(from: resolved, sourceSlice: 0, sourceLevel: 0,
                  sourceOrigin: MTLOrigin(x: 0, y: 0, z: 0),
                  sourceSize: MTLSize(width: side, height: side, depth: 1),
                  to: pixels, destinationOffset: 0,
                  destinationBytesPerRow: bytesPerRow, destinationBytesPerImage: bytesPerRow * side)
        blit.endEncoding()
        commands.commit()
        commands.waitUntilCompleted()
        #expect(commands.error == nil)

        let raw = UnsafeRawBufferPointer(start: pixels.contents(), count: bytesPerRow * side)
        return [UInt8](raw)
    }

    @Test(.enabled(if: hasGPU))
    func testShadersCompileAndFrameShowsBlueDiamondOnClearBackground() throws {
        let side = 128
        let pixels = try Self.drawFrame(side: side)

        func pixel(x: Int, y: Int) -> (blue: UInt8, green: UInt8, red: UInt8, alpha: UInt8) {
            let offset = (y * side + x) * 4
            return (pixels[offset], pixels[offset + 1], pixels[offset + 2], pixels[offset + 3])
        }

        // The cut is opaque and blue in the middle; the corners of its box are clear.
        let middle = pixel(x: side / 2, y: side / 2)
        #expect(middle.alpha == 255)
        #expect(middle.blue > 200)
        #expect(middle.blue > middle.red)
        for corner in [pixel(x: 1, y: 1), pixel(x: side - 2, y: 1),
                       pixel(x: 1, y: side - 2), pixel(x: side - 2, y: side - 2)] {
            #expect(corner.alpha == 0)
        }

        // The model leaves room around the diamond, and the diamond is not a speck.
        var covered = 0
        for index in stride(from: 3, to: pixels.count, by: 4) where pixels[index] > 127 {
            covered += 1
        }
        let coverage = Double(covered) / Double(side * side)
        #expect(coverage > 0.2 && coverage < 0.7)
    }

    @Test(.enabled(if: hasGPU))
    func testFrameChangesAsDiamondTurns() throws {
        let faceOn = try Self.drawFrame(side: 64)
        let turned = try Self.drawFrame(side: 64, yaw: .pi / 5)
        #expect(faceOn != turned)
    }
}
#endif

#if canImport(UIKit) && canImport(MetalKit)
import UIKit

/// The view that hosts the model: it draws only while it is in a window, and
/// nothing keeps it alive once it has been taken down.
@MainActor
struct DiamondModelViewTests {

    private func waitUntil(_ condition: () -> Bool) async {
        for _ in 0..<300 where !condition() {
            try? await Task.sleep(for: .milliseconds(100))
        }
    }

    @Test(.enabled(if: DiamondRendererTests.hasGPU))
    func testModelViewDrawsOnlyInWindowAndIsReleasedAfterStop() async {
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 200, height: 200))
        window.isHidden = false

        var view: DiamondModelUIView? = DiamondModelUIView(pressScale: 1.7)
        weak var released = view
        view?.frame = CGRect(x: 0, y: 0, width: 120, height: 120)
        view?.start()
        #expect(view?.isDrawing == false)

        // The shaders compile off the main thread; frames start once they are ready.
        window.addSubview(view!)
        await waitUntil { view?.isDrawing == true }
        #expect(view?.isDrawing == true)

        view?.removeFromSuperview()
        #expect(view?.isDrawing == false)
        window.addSubview(view!)
        #expect(view?.isDrawing == true)

        view?.removeFromSuperview()
        view?.stop()
        #expect(view?.isDrawing == false)
        view = nil
        await waitUntil { released == nil }
        #expect(released == nil)
    }
}
#endif
