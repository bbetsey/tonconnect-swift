import Foundation
import SwiftUI
import Testing
import CoreImage
@testable import TonConnectUI

/// The port of upstream's `squircle-qr.ts`: which corners are rounded, where
/// the finder patterns are, which modules the hole leaves out, and that the
/// drawn code still decodes at error-correction level L.
struct SquircleQRTests {

    /// A 21×21 matrix (the size of a version 1 code) with only `dark` set:
    /// (row, col) pairs, all outside the finder patterns.
    private static func matrix(dark: [(Int, Int)], size: Int = 21) -> QRMatrix {
        var grid = [Bool](repeating: false, count: size * size)
        for (row, col) in dark { grid[row * size + col] = true }
        return QRMatrix(size: size, dark: grid)
    }

    private static func dataShapes(_ matrix: QRMatrix, hole: SquircleQR.Hole? = nil) -> [SquircleQR.Shape] {
        SquircleQR.shapes(matrix: matrix, hole: hole).filter {
            if case .finder = $0 { return false }
            return true
        }
    }

    private static let round = SquircleQR.moduleRadius

    private static func isClose(_ a: CGPoint, _ b: CGPoint) -> Bool {
        abs(a.x - b.x) < 1e-9 && abs(a.y - b.y) < 1e-9
    }

    // MARK: - corner rounding

    @Test func testLoneModuleIsRoundedAtEveryCorner() {
        let shapes = Self.dataShapes(Self.matrix(dark: [(10, 10)]))
        #expect(shapes == [.run(row: 10, col: 10, length: 1, radii: .all(Self.round))])
    }

    @Test func testHorizontalRunIsOneShapeRoundedAtItsEnds() {
        let shapes = Self.dataShapes(Self.matrix(dark: [(10, 9), (10, 10), (10, 11)]))
        #expect(shapes == [.run(row: 10, col: 9, length: 3, radii: .all(Self.round))])
    }

    @Test func testVerticalPairKeepsSquareCornersWhereTheModulesMeet() {
        let shapes = Self.dataShapes(Self.matrix(dark: [(10, 10), (11, 10)]))
        let top = SquircleQR.CornerRadii(topLeft: Self.round, topRight: Self.round, bottomRight: 0, bottomLeft: 0)
        let bottom = SquircleQR.CornerRadii(topLeft: 0, topRight: 0, bottomRight: Self.round, bottomLeft: Self.round)
        #expect(shapes == [
            .run(row: 10, col: 10, length: 1, radii: top),
            .run(row: 11, col: 10, length: 1, radii: bottom),
        ])
    }

    @Test func testDiagonalNeighbourDoesNotSquareACorner() {
        // Only the modules along a corner's sides count, as upstream's rule does.
        let shapes = Self.dataShapes(Self.matrix(dark: [(10, 10), (11, 11)]))
        #expect(shapes == [
            .run(row: 10, col: 10, length: 1, radii: .all(Self.round)),
            .run(row: 11, col: 11, length: 1, radii: .all(Self.round)),
        ])
    }

    @Test func testLShapeGetsAFilletInItsInnerCorner() {
        // Dark above, to the left and diagonally above-left of the light (11, 11).
        let shapes = Self.dataShapes(Self.matrix(dark: [(10, 10), (10, 11), (11, 10)]))
        #expect(shapes.contains(.fillet(x: 11, y: 11, dx: 1, dy: 1)))
        #expect(shapes.filter { if case .fillet = $0 { return true }; return false }.count == 1)
    }

    @Test func testFilletPointsIntoTheLightModuleFromEachCorner() {
        // A light module ringed by dark ones gets a fillet in all four corners.
        let ring = [(9, 9), (9, 10), (9, 11), (10, 9), (10, 11), (11, 9), (11, 10), (11, 11)]
        let fillets = Self.dataShapes(Self.matrix(dark: ring)).filter {
            if case .fillet = $0 { return true }; return false
        }
        #expect(fillets == [
            .fillet(x: 10, y: 10, dx: 1, dy: 1),
            .fillet(x: 11, y: 10, dx: -1, dy: 1),
            .fillet(x: 11, y: 11, dx: -1, dy: -1),
            .fillet(x: 10, y: 11, dx: 1, dy: -1),
        ])
    }

    @Test func testLoneModuleOutlineMatchesUpstreamPath() {
        // Upstream draws a lone module at (2, 3) as
        // M2.5 3C2.86 3 3 3.14 3 3.5L3 3.5C3 3.86 2.86 4 2.5 4L2.5 4
        // C2.14 4 2 3.86 2 3.5L2 3.5C2 3.14 2.14 3 2.5 3Z
        let elements = SquircleQR.roundedRect(x: 2, y: 3, width: 1, height: 1, radii: .all(0.5))
        #expect(elements.first == .move(CGPoint(x: 2.5, y: 3)))
        guard case let .curve(to, control1, control2) = elements[1] else {
            Issue.record("expected the top right corner's curve, got \(elements[1])")
            return
        }
        #expect(Self.isClose(to, CGPoint(x: 3, y: 3.5)))
        #expect(Self.isClose(control1, CGPoint(x: 2.86, y: 3)))
        #expect(Self.isClose(control2, CGPoint(x: 3, y: 3.14)))
        #expect(elements.last == .close)
        #expect(elements.count == 9)
    }

    // MARK: - finder patterns

    @Test func testFinderCoversTheThreeCornersOnly() {
        let count = 21
        #expect(SquircleQR.isFinder(row: 0, col: 0, count: count))
        #expect(SquircleQR.isFinder(row: 6, col: 6, count: count))
        #expect(SquircleQR.isFinder(row: 0, col: 14, count: count))
        #expect(SquircleQR.isFinder(row: 14, col: 6, count: count))
        #expect(!SquircleQR.isFinder(row: 7, col: 7, count: count))
        #expect(!SquircleQR.isFinder(row: 0, col: 13, count: count))
        #expect(!SquircleQR.isFinder(row: 20, col: 20, count: count))
    }

    @Test func testFinderModulesAreNotDrawnAsRunsAndThreeFindersAreAdded() {
        // Dark modules inside a finder are drawn by the finder shape, not as data.
        let shapes = SquircleQR.shapes(matrix: Self.matrix(dark: [(0, 0), (3, 3), (20, 0)]), hole: nil)
        #expect(shapes == [.finder(x: 0, y: 0), .finder(x: 14, y: 0), .finder(x: 0, y: 14)])
    }

    @Test func testFinderRingIsCutOutByReversedWinding() {
        let elements = SquircleQR.elements(of: .finder(x: 0, y: 0))
        // Three closed outlines: the outer square, the reversed ring, the centre.
        #expect(elements.filter { $0 == .close }.count == 3)
        let path = SquircleQR.path(elements, moduleSide: 1)
        #expect(path.contains(CGPoint(x: 0.5, y: 3.5)))     // on the ring
        #expect(!path.contains(CGPoint(x: 1.5, y: 3.5)))    // the light gap
        #expect(path.contains(CGPoint(x: 3.5, y: 3.5)))     // the centre square
    }

    // MARK: - hole

    @Test func testHoleMatchesUpstreamForTheSheetCard() {
        // 272pt card less 16pt padding: a 240pt code, a 60pt logo area.
        // 61 modules: ceil(60 / (240 / 61)) = 16, made odd like 61: 17.
        #expect(SquircleQR.hole(moduleCount: 61, codeSide: 240, logoSide: 60) == .init(start: 22, size: 17))
        // 65 modules: ceil(16.25) = 17, already odd.
        #expect(SquircleQR.hole(moduleCount: 65, codeSide: 240, logoSide: 60) == .init(start: 24, size: 17))
    }

    @Test func testHoleIsASuperellipseByModuleCentre() {
        let hole = SquircleQR.Hole(start: 22, size: 17)
        #expect(SquircleQR.isInHole(row: 30, col: 30, hole: hole))          // the centre
        #expect(SquircleQR.isInHole(row: 30, col: 22, hole: hole))          // the middle of an edge
        #expect(!SquircleQR.isInHole(row: 22, col: 22, hole: hole))         // the square's corner
        #expect(!SquircleQR.isInHole(row: 30, col: 21, hole: hole))         // just outside
        #expect(!SquircleQR.isInHole(row: 30, col: 30, hole: nil))
    }

    @Test func testModulesInTheHoleAreLeftOut() {
        let hole = SquircleQR.Hole(start: 7, size: 7)
        let shapes = Self.dataShapes(Self.matrix(dark: [(10, 10), (10, 17)]), hole: hole)
        #expect(shapes == [.run(row: 10, col: 17, length: 1, radii: .all(Self.round))])
    }

    // MARK: - decoding

    /// Connect links shaped as the engines build them: the universal `tc://`
    /// link of the home QR and a wallet's own universal link.
    private static let links = [
        "tc://?v=2&id=" + String(repeating: "3f9a1c2b", count: 8)
            + "&r=%7B%22manifestUrl%22:%22https:%5C/%5C/bbetsey.github.io%5C/tc-m%5C/demo.json%22,"
            + "%22items%22:%5B%7B%22name%22:%22ton_addr%22%7D,%7B%22name%22:%22ton_proof%22,"
            + "%22payload%22:%22tcui-8C1D5A2E-6F43-4B7A-9E10-2D3C4B5A6F78%22%7D%5D%7D",
        "https://app.tonkeeper.com/ton-connect?v=2&id=" + String(repeating: "3f9a1c2b", count: 8)
            + "&r=%7B%22manifestUrl%22:%22https:%5C/%5C/bbetsey.github.io%5C/tc-m%5C/demo.json%22,"
            + "%22items%22:%5B%7B%22name%22:%22ton_addr%22%7D,%7B%22name%22:%22ton_proof%22,"
            + "%22payload%22:%22tcui-8C1D5A2E-6F43-4B7A-9E10-2D3C4B5A6F78%22%7D%5D%7D",
    ]

    @Test(arguments: links)
    @MainActor
    func testDrawnCodeWithItsHoleDecodesAtLevelL(link: String) throws {
        let url = try #require(URL(string: link))
        // The sheet's card: 16pt of white around the 240pt code.
        let card = QRCodeView(url: url, logoSide: 60)
            .padding(16)
            .frame(width: 272, height: 272)
            .background(Color.white)
        let renderer = ImageRenderer(content: card)
        renderer.scale = 2
        let image = try #require(renderer.cgImage)

        // CIDetector rather than Vision: Vision's barcode request cannot create
        // its inference context on the iOS simulator.
        let detector = try #require(CIDetector(ofType: CIDetectorTypeQRCode, context: nil,
                                               options: [CIDetectorAccuracy: CIDetectorAccuracyHigh]))
        let payloads = detector.features(in: CIImage(cgImage: image))
            .compactMap { ($0 as? CIQRCodeFeature)?.messageString }
        #expect(payloads == [url.absoluteString])
    }
}
