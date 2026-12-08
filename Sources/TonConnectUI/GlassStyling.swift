import SwiftUI

/// Liquid Glass adoption. The package keeps its iOS 16 baseline: on iOS and
/// macOS 26 and later it draws the system's Liquid Glass unless the app asks
/// for `TonConnectLook.classic`, on earlier systems the classic look of
/// `@tonconnect/ui` (see `SurfaceLook`). Every surface goes through these
/// helpers, each reading the look from the environment.
extension View {
    /// The brand capsule: tinted interactive Liquid Glass, or the flat
    /// accent-colour capsule in the classic look.
    func tcBrandCapsuleBackground() -> some View {
        modifier(BrandCapsuleBackground())
    }

    /// A utility circle (the operation sheet's close cross): interactive
    /// Liquid Glass, or in the classic look the picker's header chip, so the
    /// two sheets' close buttons match.
    func tcCircleGlassBackground() -> some View {
        modifier(CircleGlassBackground())
    }

    /// The picker's header circle buttons: interactive Liquid Glass, or
    /// upstream's chip in the classic look.
    func tcHeaderCircleBackground() -> some View {
        modifier(CircleGlassBackground())
    }

    /// The operation sheet's secondary buttons (Close): `.glass`, or the grey
    /// bordered capsule in the classic look.
    func tcSecondaryButtonStyle() -> some View {
        modifier(SecondaryButtonStyle())
    }

    /// Its primary button (Retry): `.glassProminent`, or `.borderedProminent`
    /// in the classic look.
    func tcProminentButtonStyle() -> some View {
        modifier(ProminentButtonStyle())
    }
}

private struct BrandCapsuleBackground: ViewModifier {
    @Environment(\.tcSurfaceLook) private var look

    @ViewBuilder
    func body(content: Content) -> some View {
        if #available(iOS 26.0, macOS 26.0, *), look == .liquidGlass {
            content.glassEffect(.regular.tint(Color.accentColor).interactive(), in: Capsule())
        } else {
            content.background(Color.accentColor, in: Capsule())
        }
    }
}

private struct CircleGlassBackground: ViewModifier {
    @Environment(\.tcSurfaceLook) private var look

    @ViewBuilder
    func body(content: Content) -> some View {
        if #available(iOS 26.0, macOS 26.0, *), look == .liquidGlass {
            content.glassEffect(.regular.interactive(), in: Circle())
        } else {
            content.tcChipBackground(in: Circle(), lightOpacity: 0.32)
        }
    }
}

private struct SecondaryButtonStyle: ViewModifier {
    @Environment(\.tcSurfaceLook) private var look

    @ViewBuilder
    func body(content: Content) -> some View {
        if #available(iOS 26.0, macOS 26.0, *), look == .liquidGlass {
            content.buttonStyle(.glass)
                .buttonBorderShape(.capsule)
        } else {
            content.buttonStyle(.bordered)
                .buttonBorderShape(.capsule)
                .tint(.gray)
        }
    }
}

private struct ProminentButtonStyle: ViewModifier {
    @Environment(\.tcSurfaceLook) private var look

    @ViewBuilder
    func body(content: Content) -> some View {
        if #available(iOS 26.0, macOS 26.0, *), look == .liquidGlass {
            content.buttonStyle(.glassProminent)
                .buttonBorderShape(.capsule)
        } else {
            content.buttonStyle(.borderedProminent)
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

/// Upstream's icons, kept as template vectors in the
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

/// Upstream's `chip` surface: lighter than the sheet in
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

/// Upstream's `TelegramConnectButton` on every OS version: the
/// `telegramButton` blue, a white wash fading down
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

/// Upstream's small `Button` (scale `m`):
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
    /// landscape, iPad); upstream's `max-width: 440px`.
    static let contentMaxWidth: CGFloat = 440
}

// MARK: - the look of the sheets

/// The look of the package's views: the button, the wallet picker and the
/// operation sheet. Set it with `tonConnectLook(_:)`.
public enum TonConnectLook: Sendable {
    /// The system's Liquid Glass on iOS and macOS 26 and later, the classic
    /// look on earlier systems. The default.
    case liquidGlass
    /// The classic look of `@tonconnect/ui` on every system version.
    case classic
}

public extension View {
    /// Sets the look of the TonConnectUI views inside this view.
    ///
    /// The views read it from the SwiftUI environment, and a sheet's content
    /// inherits the environment of the view the sheet is attached to. Apply it
    /// to the app's root, above ``TonConnectButton``, and after
    /// `tonConnectOperationSheet(_:)`: applied before it, it does not reach
    /// the operation sheet.
    ///
    /// ```swift
    /// ContentView()
    ///     .tonConnectOperationSheet(tonConnect)
    ///     .tonConnectLook(.classic)
    /// ```
    ///
    /// - Parameter look: ``TonConnectLook/liquidGlass`` unless set.
    func tonConnectLook(_ look: TonConnectLook) -> some View {
        environment(\.tonConnectLook, look)
    }
}

private struct TonConnectLookKey: EnvironmentKey {
    static let defaultValue: TonConnectLook = .liquidGlass
}

extension EnvironmentValues {
    /// The look the app asked for (`View.tonConnectLook(_:)`).
    var tonConnectLook: TonConnectLook {
        get { self[TonConnectLookKey.self] }
        set { self[TonConnectLookKey.self] = newValue }
    }

    /// The look the package's surfaces draw: the app's choice on this system.
    var tcSurfaceLook: SurfaceLook {
        SurfaceLook(tonConnectLook)
    }
}

// MARK: - the operation sheet's motion

/// How the operation sheet shows an outcome: a success, a decline, a wallet
/// error or a lost connection. Set it with `tonConnectOutcomeAnimation(_:)`.
public enum TonConnectOutcomeAnimation: Sendable {
    /// As in `@tonconnect/ui`: the badge and the title change in place with a
    /// short fade. The default.
    case plain
    /// The package's own animation: the pending texts are drawn into the
    /// wallet's icon, the icon travels and turns into the outcome's badge, and
    /// a success sends a green wave across the sheet. With Reduce Motion on
    /// the sheet stays plain.
    case expressive
}

public extension View {
    /// Sets how the operation sheet inside this view shows an outcome.
    ///
    /// Like `tonConnectLook(_:)`, it is read from the SwiftUI environment:
    /// apply it to the app's root, after `tonConnectOperationSheet(_:)`.
    ///
    /// ```swift
    /// ContentView()
    ///     .tonConnectOperationSheet(tonConnect)
    ///     .tonConnectOutcomeAnimation(.expressive)
    /// ```
    ///
    /// - Parameter animation: ``TonConnectOutcomeAnimation/plain`` unless set.
    func tonConnectOutcomeAnimation(_ animation: TonConnectOutcomeAnimation) -> some View {
        environment(\.tonConnectOutcomeAnimation, animation)
    }
}

private struct TonConnectOutcomeAnimationKey: EnvironmentKey {
    static let defaultValue: TonConnectOutcomeAnimation = .plain
}

extension EnvironmentValues {
    /// What the app asked for (`View.tonConnectOutcomeAnimation(_:)`).
    var tonConnectOutcomeAnimation: TonConnectOutcomeAnimation {
        get { self[TonConnectOutcomeAnimationKey.self] }
        set { self[TonConnectOutcomeAnimationKey.self] = newValue }
    }

    /// Whether the operation sheet shows its outcomes plainly: the app's
    /// choice, or Reduce Motion whatever the app chose.
    var tcPlainOutcome: Bool {
        OutcomeMotionChoice.isPlain(tonConnectOutcomeAnimation, reduceMotion: accessibilityReduceMotion)
    }
}

enum OutcomeMotionChoice {
    static func isPlain(_ animation: TonConnectOutcomeAnimation, reduceMotion: Bool) -> Bool {
        reduceMotion || animation == .plain
    }
}

/// Which look the surfaces have: the system's Liquid Glass, or the classic
/// look of `@tonconnect/ui`. Liquid Glass only exists on iOS and macOS 26 and
/// later.
enum SurfaceLook: Equatable {
    case liquidGlass
    case classic

    /// The look for `look` on this system. The one place that decides.
    init(_ look: TonConnectLook) {
        self = Self.resolve(look, systemHasLiquidGlass: Self.systemHasLiquidGlass)
    }

    /// The look for `look` on a system with or without Liquid Glass.
    static func resolve(_ look: TonConnectLook, systemHasLiquidGlass: Bool) -> SurfaceLook {
        switch look {
        case .liquidGlass: return systemHasLiquidGlass ? .liquidGlass : .classic
        case .classic: return .classic
        }
    }

    /// Whether this system has Liquid Glass.
    static var systemHasLiquidGlass: Bool {
        if #available(iOS 26.0, macOS 26.0, *) {
            return true
        }
        return false
    }
}

/// What sits on the sheets: the system's for `.liquidGlass`, `@tonconnect/ui`'s
/// colours for `.classic`. Hex values, `nil`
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

    static func secondaryText(_ look: SurfaceLook, _ scheme: ColorScheme) -> AnyShapeStyle {
        guard let hex = secondaryTextHex(look, scheme) else { return AnyShapeStyle(.secondary) }
        return AnyShapeStyle(color(hex))
    }

    static func toggleIconRing(_ look: SurfaceLook, _ scheme: ColorScheme) -> AnyShapeStyle {
        guard let hex = toggleIconRingHex(look, scheme) else { return AnyShapeStyle(.background) }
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
    func tcViewAllTileBackground() -> some View {
        modifier(ViewAllTileBackground())
    }

    /// The sheet's own background: the system's with Liquid Glass, solid in
    /// upstream's colour in the classic look.
    func tcSheetBackground() -> some View {
        modifier(SheetBackground())
    }
}

private struct SecondaryText: ViewModifier {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.tcSurfaceLook) private var look

    func body(content: Content) -> some View {
        content.foregroundStyle(TCPalette.secondaryText(look, colorScheme))
    }
}

private struct ViewAllTileBackground: ViewModifier {
    @Environment(\.tcSurfaceLook) private var look

    @ViewBuilder
    func body(content: Content) -> some View {
        if look == .classic {
            content.tcChipBackground(in: RoundedRectangle(cornerRadius: 16), lightOpacity: 0.5)
        } else {
            content.background(.quaternary, in: RoundedRectangle(cornerRadius: 16))
        }
    }
}

private struct SheetBackground: ViewModifier {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.tcSurfaceLook) private var look

    @ViewBuilder
    func body(content: Content) -> some View {
        if #available(iOS 16.4, macOS 13.3, *), let hex = TCPalette.sheetHex(look, colorScheme) {
            content.presentationBackground(TCPalette.color(hex))
        } else {
            content
        }
    }
}
