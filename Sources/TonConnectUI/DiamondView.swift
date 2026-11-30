import SwiftUI

/// The blue diamond of the Telegram apps (upstream `components/diamond`): a 3D
/// model that turns, spins when tapped and can be dragged, or its still image
/// where the model cannot run smoothly or motion is reduced. The still also
/// stands in for the model until its first frame, then fades out over it.
///
/// The model and the image both leave room around the diamond, so the box is
/// larger than the diamond drawn in it. Decorative, hidden from VoiceOver.
/// On macOS it is the still image alone.
struct DiamondView: View {
    var size: CGFloat
    /// How much the diamond swells while it is pressed (upstream `pressScale`).
    var pressScale: CGFloat = 1.7

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ObservedObject private var availability = DiamondAvailability.shared
    @State private var modelFailed = false
    @State private var modelHasDrawn = false

    private var showsModel: Bool {
        !reduceMotion && !availability.isDegraded && !modelFailed
    }

    var body: some View {
        ZStack {
            #if canImport(UIKit) && canImport(MetalKit)
            if showsModel {
                DiamondModelView(size: size, pressScale: pressScale,
                                 onFirstFrame: { modelHasDrawn = true },
                                 onError: { modelFailed = true })
                    .frame(width: size, height: size)
                    .onDisappear { modelHasDrawn = false }
            }
            #endif
            // The model is opaque under it, so the diamond never dims while it fades.
            Image("Diamond", bundle: .module)
                .resizable()
                .interpolation(.high)
                .scaledToFit()
                .frame(width: size, height: size)
                .opacity(showsModel && modelHasDrawn ? 0 : 1)
                .animation(showsModel ? .linear(duration: DiamondMotion.stillFadeDuration) : nil,
                           value: modelHasDrawn)
                .allowsHitTesting(false)
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}
