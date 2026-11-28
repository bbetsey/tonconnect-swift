import SwiftUI

/// The blue diamond of the Telegram apps (upstream `components/diamond`), as
/// its still image: what upstream shows where its 3D model cannot run or
/// motion is reduced. The image leaves room around the diamond, so the box is
/// larger than the diamond drawn in it. Decorative, hidden from VoiceOver.
struct DiamondView: View {
    var size: CGFloat

    var body: some View {
        Image("Diamond", bundle: .module)
            .resizable()
            .interpolation(.high)
            .scaledToFit()
            .frame(width: size, height: size)
            .accessibilityHidden(true)
    }
}
