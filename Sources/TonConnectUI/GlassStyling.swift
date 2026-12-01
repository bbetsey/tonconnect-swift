import SwiftUI

/// Liquid Glass adoption. The package keeps its iOS 16 baseline: on iOS and
/// macOS 26 and later it draws the system's Liquid Glass, on earlier systems
/// the classic look of `@tonconnect/ui` (see `SurfaceLook`). Every surface
/// goes through these helpers, each gated on availability.
extension View {
    /// The brand capsule: tinted interactive Liquid Glass on 26+, the flat
    /// accent-colour capsule below.
    @ViewBuilder
    func tcBrandCapsuleBackground() -> some View {
        if #available(iOS 26.0, macOS 26.0, *) {
            self.glassEffect(.regular.tint(Color.accentColor).interactive(), in: Capsule())
        } else {
            self.background(Color.accentColor, in: Capsule())
        }
    }

    /// A utility circle (the operation sheet's close cross): interactive
    /// Liquid Glass on 26+, below it the picker's header chip, so the two
    /// sheets' close buttons match.
    @ViewBuilder
    func tcCircleGlassBackground() -> some View {
        if #available(iOS 26.0, macOS 26.0, *) {
            self.glassEffect(.regular.interactive(), in: Circle())
        } else {
            self.tcChipBackground(in: Circle(), lightOpacity: 0.32)
        }
    }

    /// The picker's header circle buttons: interactive Liquid Glass on 26+,
    /// upstream's chip below.
    @ViewBuilder
    func tcHeaderCircleBackground() -> some View {
        if #available(iOS 26.0, macOS 26.0, *) {
            self.glassEffect(.regular.interactive(), in: Circle())
        } else {
            self.tcChipBackground(in: Circle(), lightOpacity: 0.32)
        }
    }

    /// The operation sheet's secondary buttons (Close): `.glass` on 26+, the
    /// grey bordered capsule below.
    @ViewBuilder
    func tcSecondaryButtonStyle() -> some View {
        if #available(iOS 26.0, macOS 26.0, *) {
            self.buttonStyle(.glass)
                .buttonBorderShape(.capsule)
        } else {
            self.buttonStyle(.bordered)
                .buttonBorderShape(.capsule)
                .tint(.gray)
        }
    }

    /// Its primary button (Retry): `.glassProminent` on 26+,
    /// `.borderedProminent` below.
    @ViewBuilder
    func tcProminentButtonStyle() -> some View {
        if #available(iOS 26.0, macOS 26.0, *) {
            self.buttonStyle(.glassProminent)
                .buttonBorderShape(.capsule)
        } else {
            self.buttonStyle(.borderedProminent)
                .buttonBorderShape(.capsule)
        }
    }
}

// MARK: - the picker's own surfaces
//
// The wallet picker's controls shrink while pressed (`PressScaleButtonStyle`),
// which a system button style cannot be asked to do, so their labels draw their
// own backgrounds with the helpers below.

extension Color {
    /// Upstream's `connectButton.background`: the blue of its default buttons,
    /// the waiting ring and Gram Wallet's glow, light and dark.
    static func tcConnectBlue(_ colorScheme: ColorScheme) -> Color {
        colorScheme == .dark
            ? Color(red: 0x1E / 255, green: 0xAE / 255, blue: 0xFB / 255)
            : Color(red: 0x00 / 255, green: 0x98 / 255, blue: 0xEA / 255)
    }
}

/// Upstream's icons (`components/icons`), kept as template vectors in the
/// package's asset catalog and drawn in the colour around them.
enum TCGlyph: String {
    /// `QRIcon`, 16×17.
    case qr = "QRGlyph"
    /// `CloseIcon`, 16×16.
    case close = "CloseGlyph"
    /// `ArrowIcon` pointing left, 16×16, a 1.5 stroke with round ends.
    case back = "BackGlyph"
    /// `RetryIcon`, 17×16.
    case retry = "RetryGlyph"

    /// The icon's own size, its SVG's `width` and `height`.
    var size: CGSize {
        switch self {
        case .qr: return CGSize(width: 16, height: 17)
        case .close, .back: return CGSize(width: 16, height: 16)
        case .retry: return CGSize(width: 17, height: 16)
        }
    }

    /// The side of the box the round header buttons draw their icon in
    /// (upstream `sheetIconButton`: `& > svg { width: 22px; height: 22px }`).
    static let sheetIconSide: CGFloat = 22

    var view: some View {
        Image(rawValue, bundle: .module)
            .resizable()
            .scaledToFit()
            .accessibilityHidden(true)
    }
}

/// Upstream's `chip` surface (`styles/chip.ts`): lighter than the sheet in
/// either theme — near-white with a soft shadow in the light one, a wash of
/// blue-grey in the dark one — with a thin light edge along the top.
struct ChipBackground<S: InsettableShape>: View {
    var shape: S
    /// How white the chip is in the light theme (upstream `lightOpacity`).
    var lightOpacity: Double

    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let isDark = colorScheme == .dark
        ZStack {
            if !isDark {
                // `0 1px 4px rgba(0, 0, 0, 0.12)`, outside the shape only: a CSS
                // box shadow does not show through a translucent box.
                shape
                    .fill(.black)
                    .shadow(color: .black.opacity(0.12), radius: 2, y: 1)
                    .padding(8)
                    .mask {
                        ZStack {
                            Rectangle()
                            shape.padding(8).blendMode(.destinationOut)
                        }
                        .compositingGroup()
                    }
                    .padding(-8)
            }
            shape.fill(isDark
                       ? Color(red: 0x93 / 255, green: 0xA5 / 255, blue: 0xB8 / 255).opacity(0.14)
                       : Color.white.opacity(lightOpacity))
            // `inset 0 1px 1px 0` of white: the light falling on the top edge.
            shape.strokeBorder(LinearGradient(colors: [.white.opacity(isDark ? 0.08 : 0.9), .white.opacity(0)],
                                              startPoint: .top, endPoint: UnitPoint(x: 0.5, y: 0.5)),
                               lineWidth: 1)
        }
        .allowsHitTesting(false)
    }
}

extension View {
    /// Upstream's chip behind the view. A background: it adds nothing to the
    /// view's size.
    func tcChipBackground(in shape: some InsettableShape, lightOpacity: Double = 0.72) -> some View {
        background(ChipBackground(shape: shape, lightOpacity: lightOpacity))
    }

    /// The neutral pill of the picker's secondary buttons (upstream
    /// `plainFill`): the chip, half white in the light theme. Not Liquid Glass:
    /// two glass pills side by side run together into one.
    func tcSecondaryPillBackground() -> some View {
        tcChipBackground(in: Capsule(), lightOpacity: 0.5)
    }

    /// "Connect Telegram"'s fill: upstream's look, glass or not.
    func tcTelegramButtonBackground() -> some View {
        background(TelegramButtonBackground())
    }
}

/// Upstream's `TelegramConnectButton` (`components/connect-button/index.tsx`)
/// on every OS version: the `telegramButton` blue, a white wash fading down
/// from the top, a bright rim along the top edge, a faint light hairline all
/// round and a glow of its own blue below.
struct TelegramButtonBackground: View {
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        // `telegramButton` is the same colour as `connectButton.background`
        // in both of upstream's themes.
        let blue = Color.tcConnectBlue(colorScheme)
        // `linear-gradient(180deg, rgba(255,255,255,0.14) 0%, 0.04 50%, 0 100%)`
        let wash = LinearGradient(stops: [.init(color: .white.opacity(0.14), location: 0),
                                          .init(color: .white.opacity(0.04), location: 0.5),
                                          .init(color: .white.opacity(0), location: 1)],
                                  startPoint: .top, endPoint: .bottom)
        // `inset 0 1px 0.5px rgba(255,255,255,0.45)`: SwiftUI's shadow radius
        // is about half of a CSS blur.
        let rim = ShadowStyle.inner(color: .white.opacity(0.45), radius: 0.25, x: 0, y: 1)
        ZStack {
            Capsule()
                .fill(blue)
                // `0 5px 15px rgba(telegramButton, 0.25)`; the capsule is
                // opaque, so the shadow shows outside it only, as in CSS.
                .shadow(color: blue.opacity(0.25), radius: 7.5, x: 0, y: 5)
            Capsule().fill(wash.shadow(rim))
            // `inset 0 0 0 1px rgba(255,255,255,0.1)`
            Capsule().strokeBorder(Color.white.opacity(0.1), lineWidth: 1)
        }
        .allowsHitTesting(false)
    }
}

// MARK: - the small pill

/// Upstream's small `Button` (`components/button/style.ts`, scale `m`):
/// Retry, Show QR Code and Get in the picker, Open wallet on the operation
/// sheet. 15pt medium on a 20pt line, 9pt above and
/// below it, 16pt at the sides but 12pt on the side of an icon, the icon 6pt
/// from the label, a capsule (`borderRadius` `m`).
/// - `primary`, upstream's default: the connect blue, label and icon alike,
///   on a 14% tint of it, with light falling on the top edge (`primaryEdge`).
/// - `plain`: the same without the edge.
/// - `filled`: white on the connect blue, no edge.
struct SmallPill: View {
    enum Appearance { case primary, plain, filled }

    var title: String
    var glyph: TCGlyph? = nil
    var appearance: Appearance

    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let blue = Color.tcConnectBlue(colorScheme)
        HStack(spacing: 6) {
            if let glyph {
                // Each icon at its own size (QR 16×17, Retry 17×16).
                glyph.view.frame(width: glyph.size.width, height: glyph.size.height)
            }
            Text(title)
                .lineLimit(1)
        }
        .font(.subheadline.weight(.medium))
        .foregroundStyle(appearance == .filled ? Color.white : blue)
        .frame(minHeight: 20)
        .padding(.vertical, 9)
        .padding(.leading, glyph == nil ? 16 : 12)
        .padding(.trailing, 16)
        .background(SmallPillBackground(appearance: appearance, blue: blue, isDark: colorScheme == .dark))
    }
}

struct SmallPillBackground: View {
    var appearance: SmallPill.Appearance
    var blue: Color
    var isDark: Bool

    var body: some View {
        ZStack {
            Capsule().fill(appearance == .filled ? blue : blue.opacity(0.14))
            if appearance == .primary {
                // `inset 0 1px 1px 0`: white at 0.75 on the light sheet, the
                // button's blue at 0.22 on the dark one.
                InsetTopEdge(color: isDark ? blue.opacity(0.22) : Color.white.opacity(0.75))
            }
        }
        .allowsHitTesting(false)
    }
}

/// A CSS `inset 0 1px 1px` shadow in a capsule: the capsule less a copy of
/// itself 1pt lower, blurred by half the CSS blur, which leaves a soft line
/// along the top edge.
struct InsetTopEdge: View {
    var color: Color

    var body: some View {
        Capsule()
            .fill(color)
            .mask {
                ZStack {
                    Rectangle()
                    Capsule()
                        .offset(y: 1)
                        .blur(radius: 0.5)
                        .blendMode(.destinationOut)
                }
                .compositingGroup()
            }
            .clipShape(Capsule())
    }
}

// MARK: - the sheets' content width

enum SheetLayout {
    /// The widest the sheets' content gets, centred in a wider sheet (iPhone
    /// landscape, iPad): upstream's phone sheet, `max-width: 440px`
    /// (`components/modal/style.ts`). No iPhone is wider in portrait (the Pro
    /// Max models are 440pt), so portrait never meets it.
    static let contentMaxWidth: CGFloat = 440
}

// MARK: - the look of the sheets

/// Which look the sheets have on this system: the system's Liquid Glass on
/// iOS and macOS 26 and later, the classic look of `@tonconnect/ui` before
/// (Liquid Glass does not exist there). The one place that decides.
enum SurfaceLook: Equatable {
    case liquidGlass
    case classic

    static var current: SurfaceLook {
        if #available(iOS 26.0, macOS 26.0, *) {
            return .liquidGlass
        }
        return .classic
    }
}

/// What sits on the sheets: the system's for `.liquidGlass`, `@tonconnect/ui`'s
/// colours (`styles/default-colors.ts`) for `.classic`. Hex values, `nil`
/// where the system's own style applies.
enum TCPalette {
    /// The sheet: `background.primary` in the light theme, the lighter
    /// `background.tint` in the dark one (upstream's `glassSurface` where it
    /// cannot blur); `nil` = the system's sheet.
    static func sheetHex(_ look: SurfaceLook, _ scheme: ColorScheme) -> UInt32? {
        guard look == .classic else { return nil }
        return scheme == .dark ? 0x1D2633 : 0xFFFFFF
    }

    /// Secondary text, `text.secondary`; `nil` = the system's `.secondary`.
    static func secondaryTextHex(_ look: SurfaceLook, _ scheme: ColorScheme) -> UInt32? {
        guard look == .classic else { return nil }
        return scheme == .dark ? 0x93A5B8 : 0x5E6A77
    }

    /// The ring that sets the toggle's stacked icons apart
    /// (`ToggleWalletImageStyled`): white in the light theme, the tint mixed
    /// with 14% of `icon.secondary` in the dark one; `nil` = the system's
    /// background.
    static func toggleIconRingHex(_ look: SurfaceLook, _ scheme: ColorScheme) -> UInt32? {
        guard look == .classic else { return nil }
        return scheme == .dark ? 0x2E3846 : 0xFFFFFF
    }

    static func color(_ hex: UInt32) -> Color {
        Color(red: Double((hex >> 16) & 0xFF) / 255,
              green: Double((hex >> 8) & 0xFF) / 255,
              blue: Double(hex & 0xFF) / 255)
    }

    static func secondaryText(_ scheme: ColorScheme) -> AnyShapeStyle {
        guard let hex = secondaryTextHex(SurfaceLook.current, scheme) else { return AnyShapeStyle(.secondary) }
        return AnyShapeStyle(color(hex))
    }

    static func toggleIconRing(_ scheme: ColorScheme) -> AnyShapeStyle {
        guard let hex = toggleIconRingHex(SurfaceLook.current, scheme) else { return AnyShapeStyle(.background) }
        return AnyShapeStyle(color(hex))
    }
}

extension View {
    /// Secondary text (`TCPalette.secondaryText`).
    func tcSecondaryText() -> some View {
        modifier(SecondaryText())
    }

    /// The "View all wallets" folder's fill: the system's quaternary with
    /// Liquid Glass; classic, upstream's `FourWalletsCard` (the half-white chip).
    @ViewBuilder
    func tcViewAllTileBackground() -> some View {
        if SurfaceLook.current == .classic {
            self.tcChipBackground(in: RoundedRectangle(cornerRadius: 16), lightOpacity: 0.5)
        } else {
            self.background(.quaternary, in: RoundedRectangle(cornerRadius: 16))
        }
    }

    /// The sheet's own background: the system's (Liquid Glass) on 26+, solid
    /// in upstream's colour below.
    func tcSheetBackground() -> some View {
        modifier(SheetBackground())
    }
}

private struct SecondaryText: ViewModifier {
    @Environment(\.colorScheme) private var colorScheme

    func body(content: Content) -> some View {
        content.foregroundStyle(TCPalette.secondaryText(colorScheme))
    }
}

private struct SheetBackground: ViewModifier {
    @Environment(\.colorScheme) private var colorScheme

    @ViewBuilder
    func body(content: Content) -> some View {
        if #available(iOS 16.4, macOS 13.3, *), let hex = TCPalette.sheetHex(SurfaceLook.current, colorScheme) {
            content.presentationBackground(TCPalette.color(hex))
        } else {
            content
        }
    }
}
