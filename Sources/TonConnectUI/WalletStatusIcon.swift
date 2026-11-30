import SwiftUI

/// A wallet's icon showing where a request to that wallet stands (upstream
/// `components/wallet-status-icon`, 6.0.0): the icon in a ring of its own
/// shape, kept the same distance from it on every side. With an error the ring
/// turns the error colour and a badge sits in a hole cut out of the icon's
/// corner. While waiting, a lit quarter of the ring runs round it.
///
/// `success` is ours, not upstream's, for the operation sheet: the lit part
/// closes into a whole green ring, the icon's own shape rounds off into a
/// circle, a little smaller, and the picture dissolves into a green fill with
/// a white checkmark (``SuccessMorph``). The ring becomes round with it. The
/// view keeps its identity from `waiting` to `success`, so it is one icon
/// changing, not two shapes cross-fading.
struct WalletStatusIcon<Icon: View>: View {
    enum Status { case waiting, error, success }

    var status: Status
    /// A round icon, such as Telegram's: the icon is cut to a circle and the ring is round.
    var round: Bool
    @ViewBuilder var icon: () -> Icon

    @Environment(\.colorScheme) private var colorScheme

    private typealias Metrics = WalletStatusIconMetrics
    private var isSuccess: Bool { status == .success }

    var body: some View {
        ZStack {
            ring
            icon()
                .frame(width: Metrics.iconSize, height: Metrics.iconSize)
                .overlay { successFill }
                .clipShape(iconShape)
                .animation(SuccessMorph.ring, value: isSuccess)
                .mask(cutOut(center: Metrics.badgeCenter - (Metrics.boxSize - Metrics.iconSize) / 2,
                             side: Metrics.iconSize))
                // Upstream's mask clips the shadow too, so only the waiting icon casts one.
                .shadow(color: .black.opacity(status == .waiting ? 0.25 : 0), radius: 12, y: 8)
            if status == .error {
                ErrorBadge()
                    .position(x: Metrics.badgeCenter, y: Metrics.badgeCenter)
            }
        }
        // The success disc and its ring are a little smaller than the icon was.
        .scaleEffect(isSuccess ? Metrics.successScale : 1)
        .animation(SuccessMorph.ring, value: isSuccess)
        .frame(width: Metrics.boxSize, height: Metrics.boxSize)
        .accessibilityHidden(true)
    }

    /// The icon's outline: a rounded square, or a circle for a round icon and
    /// for every success. One shape with a corner radius, so that the square
    /// rounds off into the circle rather than giving way to it.
    private var iconShape: RoundedRectangle {
        RoundedRectangle(cornerRadius: Metrics.iconRadius(round: round || isSuccess), style: .circular)
    }

    /// The green fill the picture dissolves into, and the checkmark on it.
    private var successFill: some View {
        ZStack {
            Self.successColor
                .opacity(isSuccess ? 1 : 0)
                .animation(SuccessMorph.fill, value: isSuccess)
            CheckmarkShape()
                .trim(from: 0, to: isSuccess ? 1 : 0)
                .stroke(.white, style: StrokeStyle(lineWidth: Metrics.checkmarkStroke, lineCap: .round, lineJoin: .round))
                .frame(width: Metrics.checkmarkSize.width, height: Metrics.checkmarkSize.height)
                .animation(SuccessMorph.checkmark, value: isSuccess)
        }
    }

    private var ring: some View {
        let shape = RoundedRectangle(cornerRadius: Metrics.ringRadius(round: round || isSuccess), style: .circular)
        return ZStack {
            shape.stroke(ringBaseColor, lineWidth: Metrics.ringStroke)
            if status != .error {
                // Still the waiting ring's segment with a success: it grows
                // until it is the whole ring, in the success colour.
                RunningRingSegment(shape: shape, color: isSuccess ? Self.successColor : connectBlue,
                                   lineWidth: Metrics.ringStroke,
                                   length: isSuccess ? 1 : PickerMotion.ringSegmentLength)
            }
        }
        .frame(width: Metrics.ringSize, height: Metrics.ringSize)
        .shadow(color: ringGlowColor, radius: 3)
        .animation(SuccessMorph.ring, value: isSuccess)
        .frame(width: Metrics.boxSize, height: Metrics.boxSize)
        .mask(cutOut(center: Metrics.badgeCenter, side: Metrics.boxSize))
    }

    private var ringBaseColor: Color {
        switch status {
        case .waiting: return connectBlue.opacity(0.16)
        case .error: return Self.errorColor.opacity(0.75)
        case .success: return Self.successColor.opacity(0.16)
        }
    }

    private var ringGlowColor: Color {
        switch status {
        case .waiting: return connectBlue.opacity(0.45)
        case .error: return .clear
        case .success: return Self.successColor.opacity(0.45)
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

/// The sizes of ``WalletStatusIcon``: upstream's `style.ts`, for its default
/// `m` border radius. Outside the generic view so that the success wave, which
/// starts on the ring, can ask for them.
enum WalletStatusIconMetrics {
    static let boxSize: CGFloat = 92
    static let iconSize: CGFloat = 68
    static let iconRadius: CGFloat = 20
    /// The success disc and its ring, as a share of the icon's and the ring's size.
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

/// The lit part of the waiting ring (upstream's `segment`): a stretch of the
/// ring's outline with round ends, running round it for as long as it is shown.
/// One lap takes 1.4s, linear; with Reduce Motion it slows to 4s, as upstream's
/// does, rather than stopping.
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
