import SwiftUI
import CoreImage.CIFilterBuiltins

/// The QR code as upstream `@tonconnect/ui` 6.0.0 draws it: dark modules merge
/// into smooth shapes with squircle corners, the finder patterns are rounded
/// rings, and the modules under the logo are left out. CIQRCodeGenerator
/// provides the module matrix at error-correction level M; upstream draws at
/// L, and M is what repairs the hole under the logo. `SquircleQR` turns the
/// matrix into a path drawn in a Canvas.
struct QRCodeView: View {
    let url: URL
    /// The side, in points, of the logo laid over the middle; the modules under
    /// it are left out. `nil` draws every module.
    var logoSide: CGFloat? = nil

    var body: some View {
        if let matrix = QRMatrix(text: url.absoluteString) {
            Canvas { context, size in
                let side = min(size.width, size.height)
                let hole = logoSide.flatMap {
                    SquircleQR.hole(moduleCount: matrix.size, codeSide: side, logoSide: $0)
                }
                let path = SquircleQR.path(SquircleQR.elements(matrix: matrix, hole: hole),
                                           moduleSide: side / CGFloat(matrix.size))
                context.fill(path, with: .color(.black))
            }
            .aspectRatio(1, contentMode: .fit)
        } else {
            Image(systemName: "xmark.circle") // unreachable: a URL always encodes
        }
    }
}

/// A port of upstream's `squircle-qr.ts` (`@tonconnect/ui` 6.0.0): the same
/// constants, the same rule for which corners are rounded, the same finder
/// patterns and the same superellipse hole. Geometry is in module units, with
/// the origin at the top left and y pointing down.
enum SquircleQR {
    static let finderSize = 7
    /// Outer corners are rounded by half a module, so a lone module is a
    /// squircle and a line has round ends.
    static let moduleRadius: CGFloat = 0.5
    /// The finder patterns: a ring of one module around a three-module square.
    static let finderOuterRadius: CGFloat = 2.4
    static let finderInnerRadius: CGFloat = finderOuterRadius - 1
    static let finderCenterRadius: CGFloat = 1.1
    /// How far the Bézier handles reach towards a corner, relative to its
    /// radius. A circle needs 0.55; longer handles give a squircle's flatter turn.
    static let squircleHandle: CGFloat = 0.72
    /// The blank under the logo is a superellipse of this power, between a
    /// circle (2) and a square.
    static let holeShapePower: CGFloat = 4

    /// The square, in module units, holding the blank squircle the logo is laid over.
    struct Hole: Equatable {
        var start: Int
        var size: Int
    }

    struct CornerRadii: Equatable {
        var topLeft: CGFloat
        var topRight: CGFloat
        var bottomRight: CGFloat
        var bottomLeft: CGFloat

        static func all(_ radius: CGFloat) -> CornerRadii {
            CornerRadii(topLeft: radius, topRight: radius, bottomRight: radius, bottomLeft: radius)
        }
    }

    /// The parts the code is drawn from, in the order upstream emits them.
    enum Shape: Equatable {
        /// A horizontal run of dark modules, drawn as one rounded rectangle.
        case run(row: Int, col: Int, length: Int, radii: CornerRadii)
        /// The inner corner at the vertex (`x`, `y`) of a light module; `dx`
        /// and `dy` point from the vertex into the module.
        case fillet(x: Int, y: Int, dx: Int, dy: Int)
        /// A finder pattern with its top left at (`x`, `y`).
        case finder(x: Int, y: Int)
    }

    enum Element: Equatable {
        case move(CGPoint)
        case line(CGPoint)
        case curve(to: CGPoint, control1: CGPoint, control2: CGPoint)
        case close
    }

    /// Upstream's cleared middle (`index.tsx`): as many whole modules as cover
    /// `logoSide` at the code's drawn size, one more where needed to match the
    /// parity of the module count, so it sits exactly centred.
    static func hole(moduleCount: Int, codeSide: CGFloat, logoSide: CGFloat) -> Hole? {
        guard moduleCount > 0, codeSide > 0, logoSide > 0 else { return nil }
        let cellSize: CGFloat = 4
        let scale = ((codeSide / (CGFloat(moduleCount) * cellSize)) * 100_000).rounded() / 100_000
        var size = Int((logoSide / (scale * cellSize)).rounded(.up))
        if (moduleCount - size) % 2 != 0 {
            size += 1
        }
        guard size < moduleCount else { return nil }
        return Hole(start: (moduleCount - size) / 2, size: size)
    }

    static func isFinder(row: Int, col: Int, count: Int) -> Bool {
        (row < finderSize && (col < finderSize || col >= count - finderSize))
            || (row >= count - finderSize && col < finderSize)
    }

    /// By the module's centre, so the shapes around the blank follow its curve.
    static func isInHole(row: Int, col: Int, hole: Hole?) -> Bool {
        guard let hole else { return false }
        let radius = CGFloat(hole.size) / 2
        let center = CGFloat(hole.start) + radius
        return pow(abs((CGFloat(col) + 0.5 - center) / radius), holeShapePower)
            + pow(abs((CGFloat(row) + 0.5 - center) / radius), holeShapePower) <= 1
    }

    static func shapes(matrix: QRMatrix, hole: Hole?) -> [Shape] {
        let count = matrix.size

        func isDark(_ row: Int, _ col: Int) -> Bool {
            row >= 0 && col >= 0 && row < count && col < count
                && !isFinder(row: row, col: col, count: count)
                && !isInHole(row: row, col: col, hole: hole)
                && matrix.isDark(row: row, col: col)
        }

        func outerCorner(_ row: Int, _ col: Int, _ dRow: Int, _ dCol: Int) -> CGFloat {
            !isDark(row + dRow, col) && !isDark(row, col + dCol) ? moduleRadius : 0
        }

        var shapes: [Shape] = []
        for row in 0..<count {
            var col = 0
            while col < count {
                defer { col += 1 }
                if isFinder(row: row, col: col, count: count) {
                    continue
                }

                if isDark(row, col) {
                    // A corner is rounded where neither of the modules along its
                    // sides is dark, so inside a horizontal run none is: the run is
                    // one shape, rounded at its ends only.
                    var end = col
                    while isDark(row, end + 1) {
                        end += 1
                    }
                    shapes.append(.run(row: row, col: col, length: end - col + 1, radii: CornerRadii(
                        topLeft: outerCorner(row, col, -1, -1),
                        topRight: outerCorner(row, end, -1, 1),
                        bottomRight: outerCorner(row, end, 1, 1),
                        bottomLeft: outerCorner(row, col, 1, -1))))
                    col = end
                    continue
                }

                let top = isDark(row - 1, col)
                let bottom = isDark(row + 1, col)
                let left = isDark(row, col - 1)
                let right = isDark(row, col + 1)

                // An inner corner, where three dark modules meet around a light
                // one, gets a fillet.
                if top && left && isDark(row - 1, col - 1) {
                    shapes.append(.fillet(x: col, y: row, dx: 1, dy: 1))
                }
                if top && right && isDark(row - 1, col + 1) {
                    shapes.append(.fillet(x: col + 1, y: row, dx: -1, dy: 1))
                }
                if bottom && right && isDark(row + 1, col + 1) {
                    shapes.append(.fillet(x: col + 1, y: row + 1, dx: -1, dy: -1))
                }
                if bottom && left && isDark(row + 1, col - 1) {
                    shapes.append(.fillet(x: col, y: row + 1, dx: 1, dy: -1))
                }
            }
        }

        let finderOffset = count - finderSize
        for (x, y) in [(0, 0), (finderOffset, 0), (0, finderOffset)] {
            shapes.append(.finder(x: x, y: y))
        }
        return shapes
    }

    static func elements(matrix: QRMatrix, hole: Hole?) -> [Element] {
        shapes(matrix: matrix, hole: hole).flatMap(elements(of:))
    }

    static func elements(of shape: Shape) -> [Element] {
        switch shape {
        case let .run(row, col, length, radii):
            return roundedRect(x: CGFloat(col), y: CGFloat(row),
                               width: CGFloat(length), height: 1, radii: radii)
        case let .fillet(x, y, dx, dy):
            return fillet(x: CGFloat(x), y: CGFloat(y), dx: CGFloat(dx), dy: CGFloat(dy))
        case let .finder(x, y):
            return finder(x: CGFloat(x), y: CGFloat(y))
        }
    }

    /// The elements scaled to points, filled with the non-zero rule as an SVG
    /// path is by default: the reversed ring of a finder cuts it out.
    static func path(_ elements: [Element], moduleSide: CGFloat) -> Path {
        func scaled(_ point: CGPoint) -> CGPoint {
            CGPoint(x: point.x * moduleSide, y: point.y * moduleSide)
        }
        var path = Path()
        for element in elements {
            switch element {
            case .move(let point):
                path.move(to: scaled(point))
            case .line(let point):
                path.addLine(to: scaled(point))
            case let .curve(to, control1, control2):
                path.addCurve(to: scaled(to), control1: scaled(control1), control2: scaled(control2))
            case .close:
                path.closeSubpath()
            }
        }
        return path
    }

    private static func fillet(x: CGFloat, y: CGFloat, dx: CGFloat, dy: CGFloat) -> [Element] {
        let r = moduleRadius
        let handle = r - r * squircleHandle
        return [
            .move(CGPoint(x: x, y: y)),
            .line(CGPoint(x: x + dx * r, y: y)),
            .curve(to: CGPoint(x: x, y: y + dy * r),
                   control1: CGPoint(x: x + dx * handle, y: y),
                   control2: CGPoint(x: x, y: y + dy * handle)),
            .close,
        ]
    }

    /// A ring of one module around a three-module square, cut out of the outer
    /// shape by its winding.
    private static func finder(x: CGFloat, y: CGFloat) -> [Element] {
        let size = CGFloat(finderSize)
        return roundedRect(x: x, y: y, width: size, height: size, radii: .all(finderOuterRadius))
            + roundedRect(x: x + 1, y: y + 1, width: size - 2, height: size - 2,
                          radii: .all(finderInnerRadius), isReversed: true)
            + roundedRect(x: x + 2, y: y + 2, width: size - 4, height: size - 4,
                          radii: .all(finderCenterRadius))
    }

    /// A rectangle with squircle corners, clockwise unless `isReversed`, which
    /// cuts it out of a shape.
    static func roundedRect(x: CGFloat, y: CGFloat, width: CGFloat, height: CGFloat,
                            radii: CornerRadii, isReversed: Bool = false) -> [Element] {
        let right = x + width
        let bottom = y + height

        // Corners in clockwise order: the vertex, the direction the outline
        // arrives from, and its radius.
        typealias Corner = (vx: CGFloat, vy: CGFloat, inX: CGFloat, inY: CGFloat, r: CGFloat)
        let corners: [Corner] = [
            (right, y, 1, 0, radii.topRight),
            (right, bottom, 0, 1, radii.bottomRight),
            (x, bottom, -1, 0, radii.bottomLeft),
            (x, y, 0, -1, radii.topLeft),
        ]
        // Walked anticlockwise, each vertex is reached along the reverse of the
        // side that left it.
        let ordered: [Corner] = isReversed
            ? corners.reversed().map { ($0.vx, $0.vy, $0.inY, -$0.inX, $0.r) }
            : corners

        var elements: [Element] = []
        for (index, corner) in ordered.enumerated() {
            // The outline arrives along (inX, inY) and leaves turning clockwise,
            // or anticlockwise when reversed.
            let outX = isReversed ? corner.inY : -corner.inY
            let outY = isReversed ? -corner.inX : corner.inX
            let start = CGPoint(x: corner.vx - corner.inX * corner.r, y: corner.vy - corner.inY * corner.r)
            let end = CGPoint(x: corner.vx + outX * corner.r, y: corner.vy + outY * corner.r)

            elements.append(index == 0 ? .move(start) : .line(start))
            if corner.r > 0 {
                let handle = corner.r * squircleHandle
                elements.append(.curve(
                    to: end,
                    control1: CGPoint(x: start.x + corner.inX * handle, y: start.y + corner.inY * handle),
                    control2: CGPoint(x: end.x - outX * handle, y: end.y - outY * handle)))
            }
        }
        elements.append(.close)
        return elements
    }
}

/// The QR's boolean module matrix: CIQRCodeGenerator renders 1 pixel = 1 module,
/// we read the raster and trim the quiet zone (the light border). Buffer row 0
/// is the top of the image (verified empirically), so no flip is needed.
struct QRMatrix {
    let size: Int
    private let dark: [Bool]

    init(size: Int, dark: [Bool]) {
        precondition(dark.count == size * size)
        self.size = size
        self.dark = dark
    }

    func isDark(row: Int, col: Int) -> Bool { dark[row * size + col] }

    /// `correctionLevel` is CIQRCodeGenerator's: "L", "M", "Q" or "H". The
    /// default, M, repairs the hole under the logo.
    init?(text: String, correctionLevel: String = "M") {
        let filter = CIFilter.qrCodeGenerator()
        filter.message = Data(text.utf8)
        filter.correctionLevel = correctionLevel
        guard let output = filter.outputImage,
              let cg = CIContext().createCGImage(output, from: output.extent) else { return nil }

        let w = cg.width
        var pixels = [UInt8](repeating: 0, count: w * w)
        guard let ctx = CGContext(data: &pixels, width: w, height: w,
                                  bitsPerComponent: 8, bytesPerRow: w,
                                  space: CGColorSpaceCreateDeviceGray(),
                                  bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return nil }
        ctx.draw(cg, in: CGRect(x: 0, y: 0, width: w, height: w))

        // Bounding box of the dark pixels — trims away the quiet zone.
        var minX = w, minY = w, maxX = -1, maxY = -1
        for y in 0..<w {
            for x in 0..<w where pixels[y * w + x] < 128 {
                minX = min(minX, x); minY = min(minY, y)
                maxX = max(maxX, x); maxY = max(maxY, y)
            }
        }
        guard maxX >= minX else { return nil }
        let side = maxX - minX + 1
        var grid = [Bool](repeating: false, count: side * side)
        for y in 0..<side {
            for x in 0..<side {
                grid[y * side + x] = pixels[(minY + y) * w + (minX + x)] < 128
            }
        }
        self.init(size: side, dark: grid)
    }
}
