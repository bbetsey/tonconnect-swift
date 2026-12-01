import SwiftUI

/// The timings of a success on the operation sheet, counted from the moment
/// the operation succeeds. The pending screen does not give way to another
/// one: its wallet icon gathers the screen into itself and becomes the result.
///
/// 1. Inhale: the pending texts and "Open wallet" are drawn into the icon as
///    they fade, a multitude of dots gathers into a halo round it
///    (``SuccessDots``), the icon travels to where the result's badge stands
///    and is squeezed on the way, the lit part of its ring closes into a
///    whole ring and turns green.
/// 2. Morph, during the travel: the icon's shape rounds off into a circle,
///    the picture dissolves into a green fill and a white checkmark strokes
///    in on it.
/// 3. Exhale: as the icon arrives the badge springs out past its size and
///    settles, the dots are thrown outward, and the wave (``SuccessWave``)
///    leaves its ring as the recoil of that push; the haptic fires with it.
/// 4. The result's title comes out from under the badge, after the wave.
///
/// With Reduce Motion nothing travels, nothing is squeezed and there is no
/// wave: the badge fades in where it stands and the title changes.
enum SuccessMorph {
    /// The icon's travel, and the closing of its ring.
    static let gatherDuration: TimeInterval = 0.3
    /// The pending texts are gone this long after the success.
    static let pendingTextFadeDuration: TimeInterval = 0.24
    /// Drawn towards the icon, the pending texts and "Open wallet" shrink to
    /// this size and move this far on their way out. The texts are under the
    /// icon and the button farther down, so both go up.
    static let pullInScale: CGFloat = 0.55
    static let pendingTextPullOffset: CGFloat = -46
    static let openWalletPullOffset: CGFloat = -96
    /// The icon is squeezed to this size by the time it arrives...
    static let inhaleScale: CGFloat = 0.8
    /// ...then, as the wave leaves, the badge swells to this size over
    /// ``exhaleRiseDuration`` and settles back to its own.
    static let exhaleScale: CGFloat = 1.13
    static let exhaleRiseDuration: TimeInterval = 0.07
    static let exhaleSettleResponse: TimeInterval = 0.36
    static let exhaleSettleDamping = 0.72
    /// The picture starts dissolving into the green fill, and how long it takes.
    static let fillDelay: TimeInterval = 0.15
    static let fillDuration: TimeInterval = 0.25
    /// The checkmark starts stroking in, and how long it takes.
    static let checkmarkDelay: TimeInterval = 0.2
    static let checkmarkDuration: TimeInterval = 0.2
    /// The wave leaves the ring, and the haptic fires, as the icon arrives.
    static var waveDelay: TimeInterval { gatherDuration }
    /// On a retry the failure's texts are gone in this long, and only then
    /// do the pending texts start to show, so the two are not read at once.
    static let returnDelay: TimeInterval = 0.12
    /// The result's title starts coming out from under the badge once the
    /// wave has passed its place, and how long it takes.
    static let titleDelay: TimeInterval = 0.35
    static let titleFadeDuration: TimeInterval = 0.25
    /// Where the title starts from: this far up, towards the badge, and this small.
    static let titleEmergeOffset: CGFloat = -14
    static let titleEmergeScale: CGFloat = 0.9
    /// With Reduce Motion: the badge and the title fade in over this long, at once.
    static let reducedFadeDuration: TimeInterval = 0.2

    /// The moment the morph is over and only the wave's glow is still fading.
    static var morphEnd: TimeInterval {
        max(fillDelay + fillDuration, checkmarkDelay + checkmarkDuration)
    }

    /// The sheet's layout on a success: what moves the icon to the badge's place.
    static func gather(reduceMotion: Bool) -> Animation? {
        reduceMotion ? nil : inhale
    }

    /// The size the badge is heading for `elapsed` seconds after the success:
    /// squeezed until the wave leaves, swollen for a moment, then its own.
    static func badgeScaleTarget(at elapsed: TimeInterval) -> CGFloat {
        if elapsed < 0 { return 1 }
        if elapsed < waveDelay { return inhaleScale }
        if elapsed < waveDelay + exhaleRiseDuration { return exhaleScale }
        return 1
    }

    /// The moment the badge has settled, give or take the spring's tail.
    static var exhaleEnd: TimeInterval { waveDelay + exhaleRiseDuration + exhaleSettleResponse }

    /// The inhale slows towards its end, as a breath does before it is let go;
    /// the exhale that follows is abrupt.
    static var inhale: Animation { .timingCurve(0.16, 1, 0.3, 1, duration: gatherDuration) }
    static var exhaleRise: Animation { .easeOut(duration: exhaleRiseDuration) }
    static var exhaleSettle: Animation {
        .spring(response: exhaleSettleResponse, dampingFraction: exhaleSettleDamping)
    }

    static var ring: Animation { TimingCurve.standard.animation(duration: gatherDuration) }
    static var fill: Animation { .easeInOut(duration: fillDuration).delay(fillDelay) }
    static var checkmark: Animation { .easeOut(duration: checkmarkDuration).delay(checkmarkDelay) }

    static func hapticDelay(reduceMotion: Bool) -> TimeInterval {
        reduceMotion ? 0 : waveDelay
    }

    /// The pending title and subtitle: on a success they are drawn up towards
    /// the icon as they fade, and on a retry they come back plainly. With
    /// Reduce Motion they are gone at once, so nothing of the old screen is
    /// seen out of place while the result fades in.
    static func pendingTexts(reduceMotion: Bool) -> AnyTransition {
        pulledIn(by: pendingTextPullOffset, reduceMotion: reduceMotion)
    }

    /// "Open wallet": the same, from farther away.
    static func openWalletButton(reduceMotion: Bool) -> AnyTransition {
        pulledIn(by: openWalletPullOffset, reduceMotion: reduceMotion)
    }

    private static func pulledIn(by offset: CGFloat, reduceMotion: Bool) -> AnyTransition {
        guard !reduceMotion else { return .asymmetric(insertion: .opacity, removal: .identity) }
        // The way in starts at once and the fade comes late, so that the
        // texts are seen converging on the icon before they are gone.
        let geometry = AnyTransition.scale(scale: pullInScale, anchor: .top).combined(with: .offset(y: offset))
        let moved = geometry.animation(.timingCurve(0.16, 1, 0.3, 1, duration: pendingTextFadeDuration))
        let faded = AnyTransition.opacity.animation(.easeIn(duration: pendingTextFadeDuration))
        // And back, on a retry: they come out of the icon the way they went
        // in, appearing early and arriving with the icon.
        let returned = geometry.animation(TimingCurve.standard.animation(duration: gatherDuration))
        let shown = AnyTransition.opacity.animation(
            .easeOut(duration: pendingTextFadeDuration).delay(returnDelay))
        return .asymmetric(insertion: returned.combined(with: shown), removal: moved.combined(with: faded))
    }

    /// The result's title: it waits for the wave to pass, then comes out from
    /// under the badge. With Reduce Motion it only fades in. A failure's texts
    /// (`returnsUnderBadge`) also go back under it when they leave.
    static func resultTitle(reduceMotion: Bool, returnsUnderBadge: Bool = false) -> AnyTransition {
        guard !reduceMotion else {
            return .asymmetric(insertion: .opacity.animation(.easeOut(duration: reducedFadeDuration)),
                               removal: .opacity)
        }
        let emerging = AnyTransition.opacity
            .combined(with: .scale(scale: titleEmergeScale, anchor: .top))
            .combined(with: .offset(y: titleEmergeOffset))
        let comeOut = Animation.easeOut(duration: titleFadeDuration).delay(titleDelay)
        guard returnsUnderBadge else {
            return .asymmetric(insertion: emerging.animation(comeOut), removal: .opacity)
        }
        // A failure's texts leave the way they came (a retry, or the sheet
        // going): back under the badge, quickly.
        let goBack = Animation.easeIn(duration: returnDelay)
        return .asymmetric(insertion: emerging.animation(comeOut), removal: emerging.animation(goBack))
    }

    /// With Reduce Motion the result's badge is a fresh view fading in at its
    /// place, and the pending icon is gone at once.
    static var reducedBadge: AnyTransition {
        .asymmetric(insertion: .opacity.animation(.easeOut(duration: reducedFadeDuration)),
                    removal: .identity)
    }
}
