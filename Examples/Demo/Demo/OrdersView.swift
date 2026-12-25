import SwiftUI
import TonConnectCore

/// The last order as a paper receipt, and the earlier ones under it. A new
/// receipt is printed once the operation sheet has gone: `operation` is nil
/// again when its result has been seen.
struct OrdersView: View {
    @EnvironmentObject private var tonConnect: TonConnect
    @EnvironmentObject private var cafe: CafeModel
    @Environment(\.scenePhase) private var scenePhase
    @State private var printedOrder: Int?
    let openMenu: () -> Void

    /// The order to print now: nil while the sheet covers the screen, or the
    /// app is still behind the wallet.
    private var orderToPrint: Int? {
        guard tonConnect.operation == nil, scenePhase == .active,
              let number = cafe.orders.first?.number, number != printedOrder else { return nil }
        return number
    }

    var body: some View {
        ScrollView {
            VStack(spacing: CafeStyle.margin) {
                CafeHeader(title: cafe.orders.first.map { "Order \($0.number)" } ?? "Orders")
                if let order = cafe.orders.first {
                    Receipt(order: order, isPrinted: printedOrder == order.number)
                        .id(order.number)
                    earlier
                } else {
                    empty
                }
            }
            .padding(.horizontal, CafeStyle.margin)
            .padding(.bottom, 24)
        }
        .background {
            if !cafe.orders.isEmpty { CafeGround() }
        }
        .task(id: orderToPrint) {
            guard let number = orderToPrint else { return }
            // The sheet needs a moment to slide away.
            try? await Task.sleep(nanoseconds: 350_000_000)
            guard !Task.isCancelled else { return }
            printedOrder = number
        }
    }

    private var empty: some View {
        VStack(spacing: 8) {
            Dish.burger.picture
                .resizable()
                .scaledToFit()
                .frame(height: 180)
                .accessibilityHidden(true)
            Text("No orders yet").font(.title2.weight(.bold))
            Text("Pay for something from the menu and the receipt will be here.")
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
            Button("Open menu", action: openMenu)
                .buttonStyle(PrimaryButtonStyle())
                .padding(.top, 16)
        }
        .frame(maxWidth: 340)
        .padding(.top, 60)
    }

    private var earlier: some View {
        ForEach(cafe.orders.dropFirst()) { order in
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Order \(order.number)").font(.headline)
                    Text(order.lines.map { "\($0.quantity) × \($0.dish.name)" }.joined(separator: ", "))
                        .font(.subheadline)
                        .foregroundStyle(CafeStyle.paperSecondary)
                }
                Spacer(minLength: 12)
                Text("\(gram(order.total)) GRAM").font(.subheadline.weight(.semibold))
            }
            .foregroundStyle(CafeStyle.ink)
            .padding(18)
            .background(.white, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
            .frame(maxWidth: Receipt.width)
            .accessibilityElement(children: .combine)
        }
    }
}

/// The receipt, with what was ordered standing on its top edge. When
/// `isPrinted` turns true the paper comes out of a slot line by line, and the
/// food falls onto it.
private struct Receipt: View {
    static let width: CGFloat = 340
    private static let printing = 1.1

    @StateObject private var copy = CopyFeedback()
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isFinished = false
    let order: CafeModel.Order
    let isPrinted: Bool

    var body: some View {
        VStack(spacing: -34) {
            FoodStack(dishes: Array(order.lines.dishesByPrice.prefix(3)), isDropped: isFinished)
                .zIndex(1)
            paper
                .modifier(PaperFeed(progress: isPrinted ? 1 : 0))
                // Cut at the slot only: the shadow keeps its room elsewhere.
                .mask(Rectangle().padding(.horizontal, -40).padding(.bottom, -60))
                .animation(reduceMotion ? nil : .linear(duration: Self.printing), value: isPrinted)
                // Without the slot, not even the waiting paper's shadow shows.
                .opacity(reduceMotion && !isPrinted ? 0 : 1)
                .overlay(alignment: .top) { slot }
        }
        .frame(maxWidth: Self.width)
        .task(id: isPrinted) {
            guard isPrinted, !isFinished else { return }
            if !reduceMotion {
                try? await Task.sleep(nanoseconds: UInt64(Self.printing * 1_000_000_000))
                guard !Task.isCancelled else { return }
            }
            isFinished = true
            guard !reduceMotion else { return }
            try? await Task.sleep(nanoseconds: 380_000_000)
            guard !Task.isCancelled else { return }
            UIImpactFeedbackGenerator(style: .medium).impactOccurred()
        }
    }

    /// The printer's slot, gone when the paper is out.
    private var slot: some View {
        Capsule()
            .fill(CafeStyle.ink)
            .frame(height: 10)
            .padding(.horizontal, -10)
            .offset(y: -5)
            .opacity(isFinished || reduceMotion ? 0 : 1)
            .animation(.easeOut(duration: 0.25), value: isFinished)
            .accessibilityHidden(true)
    }

    private var paper: some View {
        VStack(spacing: 0) {
            Text("Payment sent").font(.title2.weight(.heavy))
            Text("Show order \(order.number) at the counter")
                .font(.subheadline)
                .foregroundStyle(CafeStyle.paperSecondary)
                .padding(.top, 4)
                .padding(.bottom, 16)
            DashedLine()
            VStack(spacing: 6) {
                ForEach(order.lines) { line in
                    row("\(line.quantity) × \(line.dish.name)") { Text(gram(line.total)) }
                }
            }
            .padding(.vertical, 14)
            DashedLine()
            HStack(alignment: .firstTextBaseline) {
                Text("Total").font(.headline)
                Spacer(minLength: 12)
                Text("\(gram(order.total)) GRAM").font(.title2.weight(.heavy))
            }
            .accessibilityElement(children: .combine)
            .padding(.vertical, 12)
            VStack(spacing: 4) {
                row("Paid from", secondary: true) { Text(shortened(order.payer, head: 4, tail: 4)) }
                row("Signed message", secondary: true) {
                    // The BOC, as the wallet returned it.
                    Button {
                        copy.copy(order.boc, id: order.boc)
                    } label: {
                        Text(copy.copiedID == order.boc ? "Copied" : shortened(order.boc, head: 6, tail: 5))
                            .font(.footnote.monospaced())
                            .contentShape(Rectangle().inset(by: -10))
                    }
                    .buttonStyle(.plain)
                    .accessibilityHint("Double-tap to copy")
                }
            }
            .font(.subheadline)
        }
        .foregroundStyle(CafeStyle.ink)
        .padding(.horizontal, 26)
        .padding(.top, 54)
        .padding(.bottom, 34)
        .background {
            TornPaper()
                .fill(.white)
                .shadow(color: .black.opacity(colorScheme == .dark ? 0 : 0.14), radius: 18, y: 12)
        }
    }

    private func row<Value: View>(_ title: String, secondary: Bool = false,
                                  @ViewBuilder value: () -> Value) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Text(title).foregroundStyle(secondary ? CafeStyle.paperSecondary : CafeStyle.ink)
            Spacer(minLength: 12)
            value()
        }
        .accessibilityElement(children: .combine)
    }
}

/// Pushes the paper down out of the slot at its top edge, a line at a time.
private struct PaperFeed: GeometryEffect {
    private static let lines = 9.0
    var progress: Double

    var animatableData: Double {
        get { progress }
        set { progress = newValue }
    }

    func effectValue(size: CGSize) -> ProjectionTransform {
        let position = min(max(progress, 0), 1) * Self.lines
        let line = position.rounded(.down)
        let step = position - line
        let fed = (line + step * step * (3 - 2 * step)) / Self.lines
        return ProjectionTransform(CGAffineTransform(translationX: 0, y: -size.height * (1 - fed)))
    }
}

private struct DashedLine: View {
    var body: some View {
        GeometryReader { proxy in
            Path { path in
                path.move(to: CGPoint(x: 0, y: 1))
                path.addLine(to: CGPoint(x: proxy.size.width, y: 1))
            }
            .stroke(CafeStyle.ink.opacity(0.18), style: StrokeStyle(lineWidth: 2, dash: [6, 5]))
        }
        .frame(height: 2)
    }
}

/// Rounded at the top, torn off in a zigzag at the bottom.
private struct TornPaper: Shape {
    func path(in rect: CGRect) -> Path {
        let radius: CGFloat = 22, tooth: CGFloat = 10, teeth = 10
        let step = rect.width / CGFloat(teeth * 2)
        var path = Path()
        path.move(to: CGPoint(x: rect.minX, y: rect.maxY))
        path.addLine(to: CGPoint(x: rect.minX, y: rect.minY + radius))
        path.addArc(center: CGPoint(x: rect.minX + radius, y: rect.minY + radius), radius: radius,
                    startAngle: .degrees(180), endAngle: .degrees(270), clockwise: false)
        path.addLine(to: CGPoint(x: rect.maxX - radius, y: rect.minY))
        path.addArc(center: CGPoint(x: rect.maxX - radius, y: rect.minY + radius), radius: radius,
                    startAngle: .degrees(270), endAngle: .degrees(0), clockwise: false)
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
        for index in 1...(teeth * 2) {
            path.addLine(to: CGPoint(x: rect.maxX - step * CGFloat(index),
                                     y: rect.maxY - (index.isMultiple(of: 2) ? 0 : tooth)))
        }
        path.closeSubpath()
        return path
    }
}
