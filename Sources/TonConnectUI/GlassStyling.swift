import SwiftUI

/// Liquid Glass adoption (iOS 26+/macOS 26+). The package keeps its iOS 16
/// baseline, so every glass touch goes through these availability-gated helpers —
/// older systems keep the exact pre-glass look. Sheet backgrounds need no code:
/// the system applies Liquid Glass to sheets automatically on 26+.
extension View {
    /// The brand capsule: tinted interactive Liquid Glass on 26+, the flat
    /// accent-color capsule below.
    @ViewBuilder
    func tcBrandCapsuleBackground() -> some View {
        if #available(iOS 26.0, macOS 26.0, *) {
            self.glassEffect(.regular.tint(Color.accentColor).interactive(), in: Capsule())
        } else {
            self.background(Color.accentColor, in: Capsule())
        }
    }

    /// A utility circle (the operation modal's close cross): interactive
    /// Liquid Glass on 26+, the quaternary fill below.
    @ViewBuilder
    func tcCircleGlassBackground() -> some View {
        if #available(iOS 26.0, macOS 26.0, *) {
            self.glassEffect(.regular.interactive(), in: Circle())
        } else {
            self.background(.quaternary, in: Circle())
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

    /// The operation modal's secondary buttons (Open wallet, Close): .glass on
    /// 26+, the gray bordered capsule below.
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

    /// Primary CTA buttons: .glassProminent on 26+, borderedProminent below.
    @ViewBuilder
    func tcProminentButtonStyle(shape: ButtonBorderShape = .capsule) -> some View {
        if #available(iOS 26.0, macOS 26.0, *) {
            self.buttonStyle(.glassProminent)
                .buttonBorderShape(shape)
        } else {
            self.buttonStyle(.borderedProminent)
                .buttonBorderShape(shape)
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

    /// The fill of the primary button, drawn behind a label: accent-tinted
    /// Liquid Glass on 26+, the flat accent capsule below.
    @ViewBuilder
    func tcProminentPillBackground() -> some View {
        if #available(iOS 26.0, macOS 26.0, *) {
            self.glassEffect(.regular.tint(Color.accentColor), in: Capsule())
        } else {
            self.background(Color.accentColor, in: Capsule())
        }
    }
}
