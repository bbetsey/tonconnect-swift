import SwiftUI

/// The timings of a success on the operation sheet, counted from the moment
/// the operation succeeds. The pending screen does not give way to another
/// one: its wallet icon gathers the screen into itself and becomes the result.
///
/// 1. Gather: the pending texts and "Open wallet" fade out, the icon travels to
///    where the result's badge stands, the lit part of its ring closes into a
///    whole ring and turns green.
/// 2. Morph, during the travel: the picture dissolves into a green fill of the
///    icon's own shape and a white checkmark strokes in on it.
/// 3. The wave (``SuccessWave``) leaves the ring as the icon arrives; the
///    haptic fires with it.
/// 4. The result's title fades in under the badge.
///
/// With Reduce Motion nothing travels and there is no wave: the badge fades in
/// where it stands and the title changes.
enum SuccessMorph {
    /// The icon's travel, and the closing of its ring.
    static let gatherDuration: TimeInterval = 0.3
    /// The pending texts are gone this long after the success.
    static let pendingTextFadeDuration: TimeInterval = 0.15
    /// The picture starts dissolving into the green fill, and how long it takes.
    static let fillDelay: TimeInterval = 0.15
    static let fillDuration: TimeInterval = 0.25
    /// The checkmark starts stroking in, and how long it takes.
    static let checkmarkDelay: TimeInterval = 0.2
    static let checkmarkDuration: TimeInterval = 0.2
    /// The wave leaves the ring, and the haptic fires, as the icon arrives.
    static var waveDelay: TimeInterval { gatherDuration }
    /// The result's title starts fading in, and how long it takes.
    static let titleDelay: TimeInterval = 0.4
    static let titleFadeDuration: TimeInterval = 0.2
    /// With Reduce Motion: the badge and the title fade in over this long, at once.
    static let reducedFadeDuration: TimeInterval = 0.2

    /// The moment the morph is over and only the wave's glow is still fading.
    static var morphEnd: TimeInterval {
        max(fillDelay + fillDuration, checkmarkDelay + checkmarkDuration)
    }

    /// The sheet's layout on a success: what moves the icon to the badge's place.
    static func gather(reduceMotion: Bool) -> Animation? {
        reduceMotion ? nil : TimingCurve.standard.animation(duration: gatherDuration)
    }

    static var ring: Animation { TimingCurve.standard.animation(duration: gatherDuration) }
    static var fill: Animation { .easeInOut(duration: fillDuration).delay(fillDelay) }
    static var checkmark: Animation { .easeOut(duration: checkmarkDuration).delay(checkmarkDelay) }

    static func hapticDelay(reduceMotion: Bool) -> TimeInterval {
        reduceMotion ? 0 : waveDelay
    }

    /// The pending title and subtitle, and "Open wallet": they leave fast and,
    /// on a retry, come back plainly. With Reduce Motion they are gone at once,
    /// so nothing of the old screen is seen out of place while the result fades in.
    static func pendingTexts(reduceMotion: Bool) -> AnyTransition {
        let removal: AnyTransition = reduceMotion
            ? .identity
            : .opacity.animation(.easeOut(duration: pendingTextFadeDuration))
        return .asymmetric(insertion: .opacity, removal: removal)
    }

    /// The result's title: it waits for the badge, then fades in.
    static func resultTitle(reduceMotion: Bool) -> AnyTransition {
        let fadeIn = reduceMotion
            ? Animation.easeOut(duration: reducedFadeDuration)
            : Animation.easeOut(duration: titleFadeDuration).delay(titleDelay)
        return .asymmetric(insertion: .opacity.animation(fadeIn), removal: .opacity)
    }

    /// With Reduce Motion the result's badge is a fresh view fading in at its
    /// place, and the pending icon is gone at once.
    static var reducedBadge: AnyTransition {
        .asymmetric(insertion: .opacity.animation(.easeOut(duration: reducedFadeDuration)),
                    removal: .identity)
    }
}
