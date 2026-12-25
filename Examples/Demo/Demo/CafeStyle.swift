import SwiftUI

/// The café's look: flat colour behind the food, black and white controls. The
/// package's blue is left to the package. The colour is also what the glass of
/// the operation sheet and of the order button has to refract.
extension Dish {
    var picture: Image { Image("Food/\(rawValue)") }

    /// The colour behind the picture, the same in light and dark.
    var tile: Color {
        switch self {
        case .burger: return Color(red: 1.00, green: 0.82, blue: 0.29)
        case .fries: return Color(red: 0.56, green: 0.83, blue: 0.97)
        case .soda: return Color(red: 1.00, green: 0.60, blue: 0.50)
        case .pizza: return Color(red: 0.65, green: 0.88, blue: 0.73)
        case .taco: return Color(red: 0.79, green: 0.74, blue: 1.00)
        case .donut: return Color(red: 1.00, green: 0.91, blue: 0.65)
        case .hotDog: return Color(red: 0.61, green: 0.88, blue: 0.86)
        case .iceCream: return Color(red: 0.66, green: 0.78, blue: 1.00)
        }
    }
}

enum CafeStyle {
    /// Text and controls on a coloured tile or on paper, in either theme.
    static let ink = Color(red: 0.10, green: 0.08, blue: 0.06)
    static let paperSecondary = Color(red: 0.42, green: 0.38, blue: 0.36)
    static let margin: CGFloat = 16
    static let gap: CGFloat = 10
    static let spring = Animation.spring(response: 0.3, dampingFraction: 0.8)
}

extension Array where Element == CafeModel.Line {
    /// The dishes, the most expensive first; the menu's order between equals.
    var dishesByPrice: [Dish] {
        enumerated()
            .sorted { ($1.element.dish.price, $0.offset) < ($0.element.dish.price, $1.offset) }
            .map(\.element.dish)
    }
}

/// The café's violet behind a whole screen, a deep one in the dark theme.
struct CafeGround: View {
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        (colorScheme == .dark ? Color(red: 0.20, green: 0.14, blue: 0.42) : Color(red: 0.64, green: 0.56, blue: 1.00))
            .ignoresSafeArea()
    }
}

/// Up to three dishes in a pile, the first in front. `scale` 1 is 222 pt high.
/// Each dish falls into its place when `isDropped` turns true.
struct FoodStack: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let dishes: [Dish]
    var scale: CGFloat = 1
    var isDropped = true

    var body: some View {
        ZStack {
            if dishes.count > 1 {
                picture(dishes[1], side: 190, delay: 0)
                    .rotationEffect(.degrees(-9))
                    .offset(x: (dishes.count > 2 ? -94 : -72) * scale)
            }
            if dishes.count > 2 {
                picture(dishes[2], side: 196, delay: 0.1)
                    .rotationEffect(.degrees(8))
                    .offset(x: 94 * scale, y: -4 * scale)
            }
            if let front = dishes.first {
                picture(front, side: 232, delay: dishes.count > 1 ? 0.2 : 0)
                    .offset(x: (dishes.count == 2 ? 40 : 0) * scale, y: 14 * scale)
            }
        }
        .frame(height: 222 * scale)
        .accessibilityHidden(true)
    }

    private func picture(_ dish: Dish, side: CGFloat, delay: Double) -> some View {
        dish.picture
            .resizable()
            .scaledToFit()
            .frame(width: side * scale, height: side * scale)
            .offset(y: isDropped ? 0 : -460)
            .animation(reduceMotion || !isDropped ? nil : .spring(response: 0.5, dampingFraction: 0.62).delay(delay),
                       value: isDropped)
    }
}

/// "0.05": nanotons as GRAM, with the two digits the café's prices have.
func gram(_ nanotons: Int64) -> String {
    (Decimal(nanotons) / 1_000_000_000)
        .formatted(.number.precision(.fractionLength(2...9)).locale(Locale(identifier: "en_US")))
}

/// A tab's heading: the title, and the wallet button beside it or, when the
/// text is too large for that, under it.
struct CafeHeader: View {
    let title: String

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack { heading; Spacer(minLength: 12); ConnectButton().fixedSize() }
            VStack(alignment: .leading, spacing: 8) { heading; ConnectButton() }
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.top, 8)
    }

    private var heading: some View {
        Text(title)
            .font(.largeTitle.weight(.heavy))
            .lineLimit(1)
            .accessibilityAddTraits(.isHeader)
    }
}

/// The main action of a screen: a capsule in the text colour.
struct PrimaryButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.headline)
            .foregroundStyle(Color(.systemBackground))
            .padding(.horizontal, 22)
            .padding(.vertical, 16)
            .frame(maxWidth: .infinity, minHeight: 56)
            .background(Color.primary, in: Capsule())
            .opacity(!isEnabled ? 0.5 : configuration.isPressed ? 0.8 : 1)
    }
}

/// A capsule of Liquid Glass where the system has it, the main action's solid
/// capsule where it does not.
struct GlassCapsuleButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        if #available(iOS 26.0, *) {
            configuration.label
                .foregroundStyle(.primary)
                .glassEffect(.regular.interactive(), in: Capsule())
        } else {
            configuration.label
                .foregroundStyle(Color(.systemBackground))
                .background(Color.primary, in: Capsule())
                .shadow(color: .black.opacity(0.2), radius: 12, y: 6)
                .opacity(configuration.isPressed ? 0.8 : 1)
        }
    }
}

/// "+", for a dish that is not in the cart yet.
struct AddButton: View {
    @EnvironmentObject private var cafe: CafeModel
    let dish: Dish

    var body: some View {
        Button { cafe.add(dish) } label: {
            Image(systemName: "plus")
                .font(.system(size: 18, weight: .bold))
                .foregroundStyle(.white)
                .frame(width: 44, height: 44)
                .background(CafeStyle.ink, in: Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Add \(dish.name)")
    }
}

/// "− 1 +", for a dish that is.
struct QuantityStepper: View {
    @EnvironmentObject private var cafe: CafeModel
    let dish: Dish
    let quantity: Int
    let ink: Color
    let fill: Color

    var body: some View {
        HStack(spacing: 0) {
            button("minus", label: "Remove one \(dish.name)") { cafe.remove(dish) }
            Text("\(quantity)")
                .font(.system(size: 17, weight: .bold).monospacedDigit())
                .frame(minWidth: 18)
                .accessibilityLabel("\(quantity) in the order")
            button("plus", label: "Add one \(dish.name)") { cafe.add(dish) }
        }
        .foregroundStyle(ink)
        .background(fill, in: Capsule())
        .fixedSize()
    }

    private func button(_ symbol: String, label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 15, weight: .bold))
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }
}
