import Foundation
import Testing
@testable import TonConnectUI

/// The 3D diamond's model data and the numbers a frame is drawn with
/// (upstream `scene.ts`, 6.0.0).
struct DiamondSceneTests {

    private func isClose(_ value: Double, _ expected: Double, tolerance: Double = 1e-9) -> Bool {
        abs(value - expected) < tolerance
    }

    // MARK: - model

    @Test func testModelLoadsFromPackageResources() throws {
        let model = try DiamondModel.load()
        #expect(model.diamondVertexCount == 4968)
        #expect(model.mainSparkleVertexCount == 1344)
        #expect(model.smallSparklesVertexCount == 384)
        #expect(model.frames.count == 1441 * 42)
        #expect(model.planes.count == 17 * 4)
        #expect(model.anchors.count == 8 * 2 * 4)
        #expect(model.widths.count == 91)
        #expect(model.camera.count == 3)
        // The file holds one more frame, a copy of the first.
        #expect(Array(model.frames.prefix(42)) == Array(model.frames.suffix(42)))
    }

    @Test func testModelRejectsFilesOfUnexpectedSize() throws {
        let model = try DiamondModel.load()
        var files: [String: [Float]] = [
            "vertices": model.vertices, "main": model.mainSparkle, "small": model.smallSparkles,
            "frames": model.frames, "planes": model.planes, "anchors": model.anchors,
            "widths": model.widths, "facetProjection": model.facetProjection, "camera": model.camera,
        ]
        #expect(throws: Never.self) { try DiamondModel(files: files) }

        files["planes"] = Array(model.planes.dropLast(4))
        #expect(throws: DiamondModel.LoadingError.unexpectedData) { try DiamondModel(files: files) }
        files["planes"] = model.planes
        files["vertices"] = Array(model.vertices.dropLast())
        #expect(throws: DiamondModel.LoadingError.unexpectedData) { try DiamondModel(files: files) }
        files["vertices"] = nil
        #expect(throws: DiamondModel.LoadingError.missingFile("vertices")) { try DiamondModel(files: files) }
    }

    @Test func testFloatsAreReadLittleEndian() {
        let data = Data([0x00, 0x00, 0x80, 0x3F, 0x00, 0x00, 0x00, 0xC0, 0xFF])
        #expect(DiamondModel.floats(data) == [1, -2])
    }

    // MARK: - math

    @Test func testProjectionKeepsUpstreamLayout() {
        let projection = DiamondScene.projection(aspectRatio: 1, cameraDistance: 6, cameraScale: 0.5,
                                                 faceOnWidth: 0.9975)
        #expect(projection.count == 16)
        #expect(isClose(projection[0], 1 / 1.52))
        #expect(isClose(projection[5], 1 / 1.52))
        #expect(isClose(projection[9], 0.12 / 1.52 * (-2.0 / 6)))
        #expect(isClose(projection[10], -2.0 / 6))
        #expect(isClose(projection[11], -2.0 / 6))
        #expect(isClose(projection[13], 0.12 / 1.52 * 2))
        #expect(isClose(projection[14], 1))
        #expect(isClose(projection[15], 2))
    }

    @Test func testModelMatrixTimesItsInverseIsIdentity() {
        let rotation = DiamondScene.modelMatrices(tilt: 0.4, turn: 2.1)
        for row in 0..<4 {
            for column in 0..<4 {
                var sum = 0.0
                for index in 0..<4 {
                    sum += rotation.model[index * 4 + row] * rotation.inverse[column * 4 + index]
                }
                #expect(isClose(sum, row == column ? 1 : 0))
            }
        }
        // Column by column: a quarter turn carries the model's +x to the viewer's -z.
        let quarter = DiamondScene.modelMatrices(tilt: 0, turn: .pi / 2)
        #expect(isClose(quarter.model[0], 0))
        #expect(isClose(quarter.model[2], -1))
    }

    @Test func testInterpolatedCubicPassesThroughTableWithFlatEnds() {
        let values = [1.0, 2, 4, 3]
        #expect(DiamondScene.interpolatedCubic(values, index: 1, t: 0) == 2)
        #expect(DiamondScene.interpolatedCubic(values, index: 1, t: 1) == 4)
        #expect(DiamondScene.interpolatedCubic(values, index: 0, t: 0) == 1)
        #expect(DiamondScene.interpolatedCubic(values, index: 2, t: 1) == 3)
        // Flat at the first value: just after it the curve has barely left.
        #expect(isClose(DiamondScene.interpolatedCubic(values, index: 0, t: 0.001), 1, tolerance: 1e-5))
    }

    @Test func testWidthScaleIsOneFaceOnAndWhenTiltedFarOver() throws {
        let widths = try DiamondModel.load().widths.map(Double.init)
        #expect(isClose(DiamondScene.widthScale(yaw: 0, tilt: 0, widths: widths), 1))
        #expect(isClose(DiamondScene.widthScale(yaw: .pi / 2, tilt: 0, widths: widths), 1))
        let diagonal = DiamondScene.widthScale(yaw: .pi / 4, tilt: 0, widths: widths)
        #expect(diagonal != 1)
        #expect(isClose(diagonal, (1 - 0.035) * widths[0] / widths[90], tolerance: 1e-6))
        #expect(isClose(DiamondScene.widthScale(yaw: .pi / 4, tilt: 1.2, widths: widths), 1))
    }

    @Test func testInterpolatedFrameBlendsNeighboursAndWrapsAfterSixSeconds() {
        var frames = [Float](repeating: 0, count: (DiamondScene.frameCount + 1) * DiamondScene.frameSize)
        for index in 0..<DiamondScene.frameSize {
            frames[index] = 1
            frames[DiamondScene.frameSize + index] = 3
            frames[DiamondScene.frameCount * DiamondScene.frameSize + index] = 1
        }
        #expect(DiamondScene.interpolatedFrame(frames, time: 0)[5] == 1)
        #expect(DiamondScene.interpolatedFrame(frames, time: 0.5 / 240)[5] == 2)
        #expect(DiamondScene.interpolatedFrame(frames, time: 1.0 / 240)[5] == 3)
        #expect(DiamondScene.interpolatedFrame(frames, time: 6)[5] == 1)
        #expect(DiamondScene.interpolatedFrame(frames, time: 6 + 1.0 / 240)[5] == 3)
    }

    @Test func testMainSparkleSitsOnFaceTurnedToViewer() {
        #expect(DiamondScene.facingFace(yaw: 0, pitch: 0).anchor == 0)
        #expect(isClose(DiamondScene.facingFace(yaw: 0, pitch: 0).maxFacing, 1))
        // Turned a little past a quarter, the face a quarter turn back faces the viewer.
        let turned = DiamondScene.facingFace(yaw: .pi / 2 + 0.1, pitch: 0)
        #expect(isClose(turned.anchor, 3 * .pi / 2))
        #expect(isClose(turned.maxFacing, cos(0.1)))
    }

    @Test func testMainSparkleShowsFaceOnAndCalmOnly() {
        #expect(isClose(DiamondScene.sparkleVisibility(maxFacing: 1, speed: 0.596), 1))
        #expect(DiamondScene.sparkleVisibility(maxFacing: 1, speed: 10) == 0)
        #expect(DiamondScene.sparkleVisibility(maxFacing: cos(.pi / 14), speed: 0.596) == 0)
        let halfTurnedAway = DiamondScene.sparkleVisibility(maxFacing: cos(.pi / 30), speed: 0.596)
        #expect(isClose(halfTurnedAway, 0.5))
    }

    // MARK: - uniforms

    @Test func testFrameUniformsFollowShaderLayout() throws {
        let model = try DiamondModel.load()
        var scene = DiamondScene(model: model)
        let uniforms = scene.frameUniforms(time: 0, frameTime: 0, yaw: 0, pitch: 0, viewportSize: 360)

        #expect(uniforms.count == 240)
        typealias Slot = DiamondScene.Slot
        #expect(Array(uniforms[Slot.parameters..<Slot.parameters + 4]) == [0, 0.72, 1, 1])
        #expect(Array(uniforms[Slot.viewport..<Slot.viewport + 4]) == [360, 360, 17, 0])
        #expect(Array(uniforms[Slot.appearance..<Slot.appearance + 4]) == [0, 0, 0, 0])
        #expect(Array(uniforms[Slot.planes..<Slot.planes + 68]) == model.planes)
        #expect(Array(uniforms[Slot.anchors..<Slot.anchors + 64]) == model.anchors)
        #expect(Array(uniforms[Slot.facetProjection..<Slot.facetProjection + 4]) == model.facetProjection)

        // The frame's vectors: gradients, light sweep, six sweeps, the sparkle's shape and halo.
        let frame = Array(model.frames.prefix(42))
        #expect(Array(uniforms[Slot.crownGradient..<Slot.crownGradient + 4]) == Array(frame[0..<4]))
        #expect(Array(uniforms[Slot.pavilionGradient..<Slot.pavilionGradient + 4]) == Array(frame[4..<8]))
        #expect(Array(uniforms[Slot.lightSweep..<Slot.lightSweep + 4]) == Array(frame[8..<12]))
        #expect(Array(uniforms[Slot.crownSweep..<Slot.crownSweep + 24]) == Array(frame[12..<36]))
        #expect(Array(uniforms[Slot.sparkleShape..<Slot.sparkleShape + 4]) == Array(frame[36..<40]))
        #expect(uniforms[Slot.sparkleHalo] == frame[40])
        // Face on and at rest: anchor 0, no squeeze, the sparkle in full.
        #expect(Array(uniforms[Slot.sparkleHalo + 1..<Slot.sparkleHalo + 4]) == [0, 1, 1])

        // The model matrix carries the camera's tilt; its last column is untouched.
        #expect(uniforms[Slot.model] == 1)
        #expect(abs(uniforms[Slot.model + 5] - cos(model.camera[0])) < 1e-6)
        #expect(uniforms[Slot.model + 15] == 1)
        #expect(uniforms[Slot.projection + 15] == Float(1 / Double(model.camera[2])))
    }

    @Test func testMainSparkleFadesWhileDiamondTurnsFast() throws {
        var scene = DiamondScene(model: try DiamondModel.load())
        _ = scene.frameUniforms(time: 0, frameTime: 1.0 / 60, yaw: 0, pitch: 0, viewportSize: 360)
        // 0.15 rad in a frame is 9 rad/s, far above the calm speed.
        let fast = scene.frameUniforms(time: 1.0 / 60, frameTime: 1.0 / 60, yaw: 0.15, pitch: 0, viewportSize: 360)
        #expect(fast[DiamondScene.Slot.sparkleHalo + 3] == 0)
    }
}
