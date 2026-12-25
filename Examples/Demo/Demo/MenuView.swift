import SwiftUI

/// The menu: a tile for each dish, and the way to the order once something is
/// in it. The view only draws `CafeModel`.
struct MenuView: View {
    @EnvironmentObject private var cafe: CafeModel
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Binding var showsOrder: Bool

    private var columns: [GridItem] {
        [GridItem(.adaptive(minimum: dynamicTypeSize.isAccessibilitySize ? 280 : 150), spacing: CafeStyle.gap)]
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: CafeStyle.margin) {
                    CafeHeader(title: "Menu")
                    LazyVGrid(columns: columns, spacing: CafeStyle.gap) {
                        ForEach(Dish.allCases) { DishTile(dish: $0) }
                    }
                }
                .padding(.horizontal, CafeStyle.margin)
                .padding(.bottom, CafeStyle.margin)
            }
            .background(Color(.systemBackground))
            .safeAreaInset(edge: .bottom, spacing: 0) {
                if cafe.cartCount > 0 { orderButton }
            }
            .animation(reduceMotion ? nil : CafeStyle.spring, value: cafe.cart)
            .toolbar(.hidden, for: .navigationBar)
            .navigationDestination(isPresented: $showsOrder) { OrderView() }
        }
    }

    private var orderButton: some View {
        Button { showsOrder = true } label: {
            HStack(spacing: 12) {
                if !dynamicTypeSize.isAccessibilitySize { orderedDishes }
                VStack(alignment: .leading, spacing: 0) {
                    Text("View order").font(.headline)
                    Text("\(cafe.cartCount) \(cafe.cartCount == 1 ? "item" : "items")")
                        .font(.subheadline)
                        .opacity(0.7)
                }
                Spacer(minLength: 12)
                Text("\(gram(cafe.cartTotal)) GRAM").font(.headline)
            }
            .padding(.leading, dynamicTypeSize.isAccessibilitySize ? 30 : 14)
            .padding(.trailing, 22)
            .padding(.vertical, 10)
            .frame(minHeight: 64)
            .contentShape(Capsule())
        }
        .buttonStyle(GlassCapsuleButtonStyle())
        .frame(maxWidth: DemoStyle.columnWidth)
        .padding(.horizontal, CafeStyle.margin)
        .padding(.vertical, 8)
        .transition(reduceMotion ? .opacity : .move(edge: .bottom).combined(with: .opacity))
    }

    /// Up to three of the ordered dishes, overlapping.
    private var orderedDishes: some View {
        HStack(spacing: -16) {
            ForEach(cafe.cart.dishesByPrice.prefix(3)) { dish in
                dish.picture
                    .resizable()
                    .scaledToFit()
                    .padding(4)
                    .frame(width: 42, height: 42)
                    .background(dish.tile, in: Circle())
                    .overlay(Circle().strokeBorder(.white, lineWidth: 2))
            }
        }
        .accessibilityHidden(true)
    }
}

private struct DishTile: View {
    @EnvironmentObject private var cafe: CafeModel
    let dish: Dish

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 0) {
                Text(dish.name).font(.headline.weight(.bold))
                Text("\(gram(dish.price)) GRAM").font(.subheadline.weight(.semibold))
            }
            .accessibilityElement(children: .combine)
            dish.picture
                .resizable()
                .scaledToFit()
                .frame(height: 142)
                .frame(maxWidth: .infinity)
                .padding(.top, -8)
                .padding(.bottom, 42)
                .accessibilityHidden(true)
        }
        .foregroundStyle(CafeStyle.ink)
        .padding(.horizontal, 14)
        .padding(.top, 12)
        .background(dish.tile)
        .overlay(alignment: .bottomTrailing) {
            Group {
                if cafe.quantity(of: dish) > 0 {
                    QuantityStepper(dish: dish, quantity: cafe.quantity(of: dish), ink: CafeStyle.ink, fill: .white)
                } else {
                    AddButton(dish: dish)
                }
            }
            .padding(8)
        }
        .clipShape(RoundedRectangle(cornerRadius: 28, style: .continuous))
    }
}
