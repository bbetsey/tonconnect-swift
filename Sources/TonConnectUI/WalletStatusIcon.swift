import SwiftUI

/// A wallet's icon showing where a request to that wallet stands (upstream
/// `components/wallet-status-icon`, 6.0.0): the icon in a ring of its own
/// shape, kept the same distance from it on every side. With an error the ring
/// turns the error colour and a badge sits in a hole cut out of the icon's
/// corner. While waiting, a lit quarter of the ring runs round it.
struct WalletStatusIcon<Icon: View>: View {
    enum Status { case waiting, error }

    var status: Status
    /// A round icon, such as Telegram's: the icon is cut to a circle and the ring is round.
    var round: Bool
    @ViewBuilder var icon: () -> Icon

    @Environment(\.colorScheme) private var colorScheme

    // Geometry as upstream's `style.ts`, for its default `m` border radius.
    private static var boxSize: CGFloat { 92 }
    private static var iconSize: CGFloat { 68 }
    private static var iconRadius: CGFloat { 20 }
    /// Clear space between the icon and the ring.
    private static var ringGap: CGFloat { 6 }
    private static var ringStroke: CGFloat { 2.5 }
    /// Where the ring's stroke runs: its centre line.
    private static var ringInset: CGFloat { (boxSize - iconSize) / 2 - ringGap - ringStroke / 2 }
    private static var ringSize: CGFloat { boxSize - ringInset * 2 }
    /// The badge's centre in the box, and the radius of the hole around it.
    private static var badgeCenter: CGFloat { boxSize - 4 - 12 }
    private static var badgeHoleRadius: CGFloat { 15 }

    var body: some View {
        ZStack {
            ring
            icon()
                .frame(width: Self.iconSize, height: Self.iconSize)
                .clipShape(iconShape)
                .mask(cutOut(center: Self.badgeCenter - (Self.boxSize - Self.iconSize) / 2,
                             side: Self.iconSize))
                // Upstream's mask clips the shadow too, so only the waiting icon casts one.
                .shadow(color: .black.opacity(status == .waiting ? 0.25 : 0), radius: 12, y: 8)
            if status == .error {
                ErrorBadge()
                    .position(x: Self.badgeCenter, y: Self.badgeCenter)
            }
        }
        .frame(width: Self.boxSize, height: Self.boxSize)
        .accessibilityHidden(true)
    }

    private var iconShape: AnyShape {
        round ? AnyShape(Circle()) : AnyShape(RoundedRectangle(cornerRadius: Self.iconRadius, style: .circular))
    }

    /// The ring's corner radius: the icon's, grown by the distance to the
    /// ring's centre line, so the ring follows the icon round its corners too.
    private var ringRadius: CGFloat {
        round ? Self.ringSize / 2 : Self.iconRadius + Self.ringGap + Self.ringStroke / 2
    }

    private var ring: some View {
        let shape = RoundedRectangle(cornerRadius: ringRadius, style: .circular)
        return ZStack {
            shape.stroke(status == .error ? Self.errorColor.opacity(0.75) : connectBlue.opacity(0.16),
                         lineWidth: Self.ringStroke)
            if status == .waiting {
                RunningRingSegment(shape: shape, color: connectBlue, lineWidth: Self.ringStroke)
            }
        }
        .frame(width: Self.ringSize, height: Self.ringSize)
        .shadow(color: status == .waiting ? connectBlue.opacity(0.45) : .clear, radius: 3)
        .frame(width: Self.boxSize, height: Self.boxSize)
        .mask(cutOut(center: Self.badgeCenter, side: Self.boxSize))
    }

    /// Opaque everywhere but, with an error, a hole round the badge.
    @ViewBuilder
    private func cutOut(center: CGFloat, side: CGFloat) -> some View {
        if status == .error {
            ZStack {
                Rectangle()
                Circle()
                    .frame(width: Self.badgeHoleRadius * 2, height: Self.badgeHoleRadius * 2)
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

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Lap(shape: shape, color: color, lineWidth: lineWidth,
            duration: PickerMotion.ringLapDuration(reduceMotion: reduceMotion))
            .id(reduceMotion) // a changed lap time starts a fresh run
    }

    private struct Lap: View {
        var shape: Outline
        var color: Color
        var lineWidth: CGFloat
        var duration: TimeInterval
        @State private var phase = 0.0

        var body: some View {
            RingSegment(outline: shape, phase: phase)
                .stroke(color, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                .onAppear {
                    withAnimation(.linear(duration: duration).repeatForever(autoreverses: false)) {
                        phase = 1
                    }
                }
        }
    }
}

/// A stretch of a closed outline, ``PickerMotion/ringSegmentLength`` of its
/// length, starting `phase` (0...1) of the way round. It carries on across the
/// outline's starting point, so a lap has no seam.
struct RingSegment<Outline: Shape>: Shape {
    var outline: Outline
    var phase: Double

    var animatableData: Double {
        get { phase }
        set { phase = newValue }
    }

    func path(in rect: CGRect) -> Path {
        let whole = outline.path(in: rect)
        var path = Path()
        for range in PickerMotion.ringSegmentRanges(phase: phase) {
            path.addPath(whole.trimmedPath(from: range.lowerBound, to: range.upperBound))
        }
        return path
    }
}
