import SwiftUI

/// A wallet's icon showing where a request to that wallet stands (after
/// @tonconnect/ui's wallet status icon): the icon in a ring of its own
/// shape, kept the same distance from it on every side. With an error the ring
/// turns the error colour and a badge sits in a hole cut out of the icon's
/// corner. While waiting, a lit quarter of the ring runs round it.
///
/// The results are for the operation sheet (``OperationOutcome``). For each
/// of them the icon's own shape rounds off into a circle, a little smaller,
/// and the picture dissolves into a fill
/// with a white glyph (``SuccessMorph``); the ring becomes round with it.
/// `success`: green with a checkmark and no ring, which fades as the icon
/// sets off. `declined`: grey with a cross, the ring opening and
/// dissolving. `walletError`: red with an exclamation mark in a red ring.
/// `networkProblem`: orange with a no-connection glyph, the ring broken into
/// dashes. The view keeps its identity between `waiting` and a result, so it
/// is one icon changing, forwards and (on a retry) backwards.
struct WalletStatusIcon<Icon: View>: View {
    typealias Status = WalletStatusIconStatus

    var status: Status
    /// A round icon, such as Telegram's: the icon is cut to a circle and the ring is round.
    var round: Bool
    @ViewBuilder var icon: () -> Icon

    @Environment(\.colorScheme) private var colorScheme

    private typealias Metrics = WalletStatusIconMetrics
    private var isResult: Bool { status.isResult }
    /// The status the result animations follow: `nil` for `waiting` and `error`.
    private var result: Status? { isResult ? status : nil }

    var body: some View {
        ZStack {
            ring
            icon()
                .frame(width: Metrics.iconSize, height: Metrics.iconSize)
                .overlay { resultFill }
                .clipShape(iconShape)
                .animation(SuccessMorph.ring, value: result)
                .mask(cutOut(center: Metrics.badgeCenter - (Metrics.boxSize - Metrics.iconSize) / 2,
                             side: Metrics.iconSize))
                // Only the waiting icon casts a shadow.
                .shadow(color: .black.opacity(status == .waiting ? 0.25 : 0), radius: 12, y: 8)
            if status == .error {
                ErrorBadge()
                    .position(x: Metrics.badgeCenter, y: Metrics.badgeCenter)
            }
        }
        // A result's disc and its ring are a little smaller than the icon was.
        .scaleEffect(isResult ? Metrics.successScale : 1)
        .animation(SuccessMorph.ring, value: result)
        .frame(width: Metrics.boxSize, height: Metrics.boxSize)
        .accessibilityHidden(true)
    }

    /// The icon's outline: a rounded square, or a circle for a round icon and
    /// for every result. One shape with a corner radius, so that the square
    /// rounds off into the circle rather than giving way to it.
    private var iconShape: RoundedRectangle {
        RoundedRectangle(cornerRadius: Metrics.iconRadius(round: round || isResult), style: .circular)
    }

    /// The fill the picture dissolves into, and the result's glyph on it.
    /// Each result has a fill and a glyph of its own, so that going back to
    /// waiting fades this result's out rather than turning into another's.
    private var resultFill: some View {
        ZStack {
            fill(for: .success)
            fill(for: .declined)
            fill(for: .walletError)
            fill(for: .networkProblem)
            CheckmarkShape()
                .trim(from: 0, to: status == .success ? 1 : 0)
                .stroke(.white, style: StrokeStyle(lineWidth: Metrics.checkmarkStroke, lineCap: .round, lineJoin: .round))
                .frame(width: Metrics.checkmarkSize.width, height: Metrics.checkmarkSize.height)
                .animation(SuccessMorph.successCheckmark, value: result)
            CrossShape()
                .trim(from: 0, to: status == .declined ? 1 : 0)
                .stroke(.white, style: StrokeStyle(lineWidth: Metrics.checkmarkStroke, lineCap: .round))
                .frame(width: Metrics.crossSize, height: Metrics.crossSize)
                .animation(SuccessMorph.checkmark, value: result)
            symbol("exclamationmark", for: .walletError)
            symbol("wifi.slash", for: .networkProblem)
        }
    }

    private func fill(for result: Status) -> some View {
        Self.color(for: result)
            .opacity(status == result ? 1 : 0)
            .animation(SuccessMorph.fill(for: self.result), value: self.result)
    }

    private func symbol(_ name: String, for result: Status) -> some View {
        Image(systemName: name)
            .font(.system(size: Metrics.symbolSize, weight: .bold))
            .foregroundStyle(.white)
            .scaleEffect(status == result ? 1 : 0.5)
            .opacity(status == result ? 1 : 0)
            .animation(SuccessMorph.checkmark, value: self.result)
    }

    private var ring: some View {
        let shape = RoundedRectangle(cornerRadius: Metrics.ringRadius(round: round || isResult), style: .circular)
        let isBroken = status == .networkProblem
        return ZStack {
            shape.stroke(ringBaseColor, lineWidth: Metrics.ringStroke)
            if status != .error {
                // Still the waiting ring's segment with a result. Success and
                // wallet error: it grows until it is the whole ring, in the
                // result's colour. Declined and network problem: it shrinks
                // to nothing, the ring opening.
                RunningRingSegment(shape: shape, color: segmentColor, lineWidth: Metrics.ringStroke,
                                   length: segmentLength)
                    .opacity(segmentLength > 0 ? 1 : 0)
                // A lost connection: the ring in dashes. Their gaps open from
                // nothing and, on a retry, close again as the segment comes back.
                BrokenRing(outline: shape, gap: isBroken ? Metrics.brokenRingGap : 0)
                    .stroke(Self.color(for: .networkProblem), lineWidth: Metrics.ringStroke)
                    .opacity(isBroken ? 1 : 0)
            }
        }
        .frame(width: Metrics.ringSize, height: Metrics.ringSize)
        .shadow(color: ringGlowColor, radius: 3)
        .animation(SuccessMorph.ring, value: result)
        // A success's ring fades as the icon sets off: the disc has no outline.
        .opacity(status == .success ? 0 : 1)
        .animation(SuccessMorph.ringRelease(for: status), value: result)
        .frame(width: Metrics.boxSize, height: Metrics.boxSize)
        .mask(cutOut(center: Metrics.badgeCenter, side: Metrics.boxSize))
    }

    private var segmentLength: Double {
        switch status {
        case .waiting, .error: return PickerMotion.ringSegmentLength
        case .success, .walletError: return 1
        case .declined, .networkProblem: return 0
        }
    }

    private var segmentColor: Color {
        switch status {
        case .waiting, .error: return connectBlue
        case .success, .declined, .walletError, .networkProblem: return Self.color(for: status)
        }
    }

    /// The fill, and the ring, of a result.
    private static func color(for result: Status) -> Color {
        switch result {
        case .success: return successColor
        case .declined: return Color(.systemGray)
        case .walletError: return Color(.systemRed)
        case .networkProblem: return Color(.systemOrange)
        case .waiting, .error: return .clear
        }
    }

    private var ringBaseColor: Color {
        switch status {
        case .waiting: return connectBlue.opacity(0.16)
        case .error: return Self.errorColor.opacity(0.75)
        case .success, .walletError: return Self.color(for: status).opacity(0.16)
        // The ring dissolves, or is replaced by its dashes.
        case .declined, .networkProblem: return .clear
        }
    }

    private var ringGlowColor: Color {
        switch status {
        case .waiting: return connectBlue.opacity(0.45)
        case .error, .declined: return .clear
        case .success, .walletError: return Self.color(for: status).opacity(0.45)
        case .networkProblem: return Self.color(for: status).opacity(0.3)
        }
    }

    /// Opaque everywhere but, with an error, a hole round the badge.
    @ViewBuilder
    private func cutOut(center: CGFloat, side: CGFloat) -> some View {
        if status == .error {
            ZStack {
                Rectangle()
                Circle()
                    .frame(width: Metrics.badgeHoleRadius * 2, height: Metrics.badgeHoleRadius * 2)
                    .position(x: center, y: center)
                    .blendMode(.destinationOut)
            }
            .frame(width: side, height: side)
            .compositingGroup()
        } else {
            Rectangle()
        }
    }

    private var connectBlue: Color { .tcConnectBlue(colorScheme) }

    /// Upstream's `icon.error`, the same in both themes.
    private static var errorColor: Color { Color(red: 0xF5 / 255, green: 0xA7 / 255, blue: 0x3B / 255) }
    /// The success green of the operation sheet, and of its wave.
    private static var successColor: Color { Color(.systemGreen) }
}

/// Where a request stands, for ``WalletStatusIcon``. Outside the generic view
/// so that it can be named without the icon's type.
enum WalletStatusIconStatus: Equatable {
    case waiting, error, success, declined, walletError, networkProblem

    /// One of the operation sheet's results, as opposed to `waiting` and `error`.
    var isResult: Bool { self != .waiting && self != .error }
}

/// The sizes of ``WalletStatusIcon``, after @tonconnect/ui, for its default
/// `m` border radius. Outside the generic view so that the success wave, which
/// starts on the ring, can ask for them.
enum WalletStatusIconMetrics {
    static let boxSize: CGFloat = 92
    static let iconSize: CGFloat = 68
    static let iconRadius: CGFloat = 20
    /// A result's disc and its ring, as a share of the icon's and the ring's size.
    static let successScale: CGFloat = 0.88
    /// Clear space between the icon and the ring.
    static let ringGap: CGFloat = 6
    static let ringStroke: CGFloat = 2.5
    /// Where the ring's stroke runs: its centre line.
    static var ringInset: CGFloat { (boxSize - iconSize) / 2 - ringGap - ringStroke / 2 }
    static var ringSize: CGFloat { boxSize - ringInset * 2 }
    /// The error badge's centre in the box, and the radius of the hole around it.
    static var badgeCenter: CGFloat { boxSize - 4 - 12 }
    static let badgeHoleRadius: CGFloat = 15
    /// The success checkmark on the filled icon.
    static let checkmarkSize = CGSize(width: 30, height: 23)
    static let checkmarkStroke: CGFloat = 5
    /// The declined cross, and the SF Symbols of the other results.
    static let crossSize: CGFloat = 22
    static let symbolSize: CGFloat = 28
    /// A lost connection breaks the ring into this many dashes, with this
    /// share of each dash's place left empty.
    static let brokenRingDashes = 14
    static let brokenRingGap: CGFloat = 0.45

    /// The icon's corner radius; half its side makes it a circle.
    static func iconRadius(round: Bool) -> CGFloat {
        round ? iconSize / 2 : iconRadius
    }

    /// The ring's corner radius: the icon's, grown by the distance to the
    /// ring's centre line, so the ring follows the icon round its corners too.
    static func ringRadius(round: Bool) -> CGFloat {
        round ? ringSize / 2 : iconRadius + ringGap + ringStroke / 2
    }
}

/// Cross: two strokes, corner to corner — trim draws one and then the other.
struct CrossShape: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: rect.minX, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
        path.move(to: CGPoint(x: rect.maxX, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.minX, y: rect.maxY))
        return path
    }
}

/// A closed outline in dashes: ``WalletStatusIconMetrics/brokenRingDashes`` of
/// them, each with `gap` (0...1) of its place left empty, half at each end.
/// With no gap it is the whole outline, so the gaps can open and close.
struct BrokenRing<Outline: Shape>: Shape {
    var outline: Outline
    var gap: CGFloat

    var animatableData: AnimatablePair<CGFloat, Outline.AnimatableData> {
        get { AnimatablePair(gap, outline.animatableData) }
        set {
            gap = newValue.first
            outline.animatableData = newValue.second
        }
    }

    /// The parts of the outline the dashes cover, as fractions of its length.
    static func dashRanges(count: Int, gap: CGFloat) -> [ClosedRange<CGFloat>] {
        guard count > 0 else { return [] }
        let place = 1 / CGFloat(count)
        let inset = place * min(max(gap, 0), 1) / 2
        return (0..<count).map { index in
            let start = CGFloat(index) * place
            return (start + inset)...(start + place - inset)
        }
    }

    func path(in rect: CGRect) -> Path {
        let whole = outline.path(in: rect)
        guard gap > 0 else { return whole }
        var path = Path()
        let ranges = Self.dashRanges(count: WalletStatusIconMetrics.brokenRingDashes, gap: gap)
        for range in ranges {
            path.addPath(whole.trimmedPath(from: range.lowerBound, to: range.upperBound))
        }
        return path
    }
}

/// Checkmark: two strokes from the left edge down and up — trim draws it "by hand".
struct CheckmarkShape: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: rect.minX, y: rect.midY + rect.height * 0.1))
        path.addLine(to: CGPoint(x: rect.width * 0.35, y: rect.maxY))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.minY))
        return path
    }
}

/// Upstream's `ErrorIcon` at its `xs` size: a 24pt box holding a circle of the
/// error colour lit from above, with a white cross.
private struct ErrorBadge: View {
    var body: some View {
        ZStack {
            Circle()
                .fill(LinearGradient(colors: [Color(red: 248 / 255, green: 193 / 255, blue: 118 / 255),
                                              Color(red: 225 / 255, green: 154 / 255, blue: 54 / 255)],
                                     startPoint: .top, endPoint: .bottom))
                .frame(width: 22, height: 22)
            Path { path in
                path.move(to: CGPoint(x: 8.5, y: 8.5))
                path.addLine(to: CGPoint(x: 15.5, y: 15.5))
                path.move(to: CGPoint(x: 15.5, y: 8.5))
                path.addLine(to: CGPoint(x: 8.5, y: 15.5))
            }
            .stroke(.white, style: StrokeStyle(lineWidth: 1.8, lineCap: .round))
        }
        .frame(width: 24, height: 24)
    }
}

/// The lit part of the waiting ring: a stretch of the ring's outline with
/// round ends, running round it for as long as it is shown. One lap takes
/// 1.4s, linear; with Reduce Motion it slows to 4s rather than stopping.
private struct RunningRingSegment<Outline: Shape>: View {
    var shape: Outline
    var color: Color
    var lineWidth: CGFloat
    /// The lit share of the ring; 1 is the whole of it.
    var length = PickerMotion.ringSegmentLength

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Lap(shape: shape, color: color, lineWidth: lineWidth, length: length,
            duration: PickerMotion.ringLapDuration(reduceMotion: reduceMotion))
            .id(reduceMotion) // a changed lap time starts a fresh run
    }

    private struct Lap: View {
        var shape: Outline
        var color: Color
        var lineWidth: CGFloat
        var length: Double
        var duration: TimeInterval
        @State private var phase = 0.0

        var body: some View {
            RingSegment(outline: shape, phase: phase, length: length)
                .stroke(color, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                .onAppear {
                    withAnimation(.linear(duration: duration).repeatForever(autoreverses: false)) {
                        phase = 1
                    }
                }
        }
    }
}

/// A stretch of a closed outline, `length` of the whole (by default
/// ``PickerMotion/ringSegmentLength``), starting `phase` (0...1) of the way
/// round. It carries on across the outline's starting point, so a lap has no
/// seam. All of it animates, each part on its own: the lap goes on while the
/// stretch grows and while the outline itself changes shape.
struct RingSegment<Outline: Shape>: Shape {
    var outline: Outline
    var phase: Double
    var length = PickerMotion.ringSegmentLength

    var animatableData: AnimatablePair<AnimatablePair<Double, Double>, Outline.AnimatableData> {
        get { AnimatablePair(AnimatablePair(phase, length), outline.animatableData) }
        set {
            phase = newValue.first.first
            length = newValue.first.second
            outline.animatableData = newValue.second
        }
    }

    func path(in rect: CGRect) -> Path {
        let whole = outline.path(in: rect)
        var path = Path()
        for range in PickerMotion.ringSegmentRanges(phase: phase, length: min(max(length, 0), 1)) {
            path.addPath(whole.trimmedPath(from: range.lowerBound, to: range.upperBound))
        }
        return path
    }
}
