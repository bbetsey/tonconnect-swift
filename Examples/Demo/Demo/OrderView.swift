import SwiftUI
import TonConnectCore

/// The cart, and the one tap that pays for it. `CafeModel` sends the
/// transaction; the operation sheet at the root narrates it.
struct OrderView: View {
    @EnvironmentObject private var tonConnect: TonConnect
    @EnvironmentObject private var cafe: CafeModel
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// The newest order when the screen opened. A newer one is this screen's,
    /// just paid: it stays drawn until the receipt takes over.
    @State private var orderBefore: Int?

    private var lines: [CafeModel.Line] {
        if let paid = cafe.orders.first, paid.number != orderBefore { return paid.lines }
        return cafe.cart
    }

    /// Up to three dishes that are not in the order, desserts first.
    private var suggestions: [Dish] {
        let candidates: [Dish] = [.donut, .iceCream, .hotDog, .fries, .soda, .taco, .pizza, .burger]
        return Array(candidates.filter { dish in !lines.contains { $0.dish == dish } }.prefix(3))
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                if lines.isEmpty {
                    Text("Nothing here yet. Add something from below.")
                        .foregroundStyle(.secondary)
                        .padding(.vertical, 12)
                } else {
                    VStack(spacing: -16) {
                        FoodStack(dishes: Array(lines.dishesByPrice.prefix(3)), scale: 0.72)
                            .frame(maxWidth: .infinity)
                            .zIndex(1)
                        card
                    }
                }
                if !suggestions.isEmpty {
                    Text(lines.isEmpty ? "Try these" : "Goes well with it")
                        .font(.title3.weight(.bold))
                        .accessibilityAddTraits(.isHeader)
                        .padding(.top, 20)
                        .padding(.bottom, 12)
                    HStack(spacing: CafeStyle.gap) {
                        ForEach(suggestions) { suggestion($0) }
                    }
                }
            }
            .frame(maxWidth: DemoStyle.columnWidth)
            .padding(.horizontal, CafeStyle.margin)
            .padding(.bottom, CafeStyle.margin)
            .frame(maxWidth: .infinity)
        }
        .background(CafeGround())
        .onAppear { orderBefore = cafe.orders.first?.number }
        .animation(reduceMotion ? nil : CafeStyle.spring, value: cafe.cart)
        .safeAreaInset(edge: .bottom, spacing: 0) { checkout }
        .navigationTitle("Your order")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.hidden, for: .tabBar)
    }

    private var card: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(lines) { line in
                if line.id != lines.first?.id { Divider() }
                row(line)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 14)
        .padding(.top, 16)
        .padding(.bottom, 4)
        .background(Color(.secondarySystemGroupedBackground),
                    in: RoundedRectangle(cornerRadius: 28, style: .continuous))
    }

    private func row(_ line: CafeModel.Line) -> some View {
        // Side by side, or stacked at the accessibility text sizes.
        let layout = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 12))
            : AnyLayout(HStackLayout(spacing: 14))
        return layout {
            line.dish.picture
                .resizable()
                .scaledToFit()
                .padding(5)
                .frame(width: 64, height: 64)
                .background(line.dish.tile, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(line.dish.name).font(.headline)
                Text("\(gram(line.dish.price)) GRAM")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            .accessibilityElement(children: .combine)
            if !dynamicTypeSize.isAccessibilitySize { Spacer(minLength: 0) }
            QuantityStepper(dish: line.dish, quantity: line.quantity, ink: .primary, fill: Color(.secondarySystemFill))
        }
        .padding(.vertical, 10)
    }

    private func suggestion(_ dish: Dish) -> some View {
        dish.tile
            .frame(height: 112)
            .overlay(alignment: .topLeading) {
                dish.picture
                    .resizable()
                    .scaledToFit()
                    .frame(width: 82, height: 82)
                    .padding(6)
                    .accessibilityHidden(true)
            }
            .overlay(alignment: .bottomTrailing) { AddButton(dish: dish).padding(6) }
            .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
    }

    private var checkout: some View {
        VStack(spacing: 12) {
            HStack(alignment: .firstTextBaseline) {
                Text("Total").font(.headline)
                Spacer(minLength: 12)
                Text("\(gram(lines.reduce(0) { $0 + $1.total })) GRAM").font(.title.weight(.bold))
            }
            .accessibilityElement(children: .combine)
            if tonConnect.account == nil {
                ConnectButton()
            } else {
                Button {
                    Task { await cafe.pay() }
                } label: {
                    if cafe.isPaying {
                        ProgressView()
                            .tint(Color(.systemBackground))
                            .accessibilityLabel("Waiting for the wallet")
                    } else {
                        Text("Pay with wallet")
                    }
                }
                .buttonStyle(PrimaryButtonStyle())
                .disabled(cafe.isPaying || cafe.cart.isEmpty)
            }
            Text("Demo: the payment goes to your own address, so it costs only the network fee.")
                .font(.footnote)
                .opacity(0.7)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: DemoStyle.columnWidth)
        .padding(.horizontal, CafeStyle.margin)
        .padding(.vertical, 12)
        .frame(maxWidth: .infinity)
        .background {
            // The dishes fade out above the total instead of being cut.
            CafeGround()
                .mask {
                    VStack(spacing: 0) {
                        LinearGradient(colors: [.clear, .black], startPoint: .top, endPoint: .bottom)
                            .frame(height: 28)
                        Color.black
                    }
                    .ignoresSafeArea()
                }
                .padding(.top, -24)
        }
    }
}
