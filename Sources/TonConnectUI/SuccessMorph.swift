import SwiftUI

/// The timings of a success on the operation sheet, counted from the moment
/// the operation succeeds. The pending screen's wallet icon becomes the result:
/// the pending texts are drawn into it, it travels to the badge's place while
/// it rounds into a green disc with a checkmark, then the badge swells and
/// settles as the wave (``SuccessWave``) and the dots (``SuccessDots``) leave
/// it, and the title comes out from under it.
///
/// With Reduce Motion nothing travels and there is no wave: the badge fades
/// in where it stands and the title changes.
enum SuccessMorph {
    /// The icon's travel, and the closing of its ring.
    static let gatherDuration: TimeInterval = 0.3
    /// The pending texts are gone this long after the success.
    static let pendingTextFadeDuration: TimeInterval = 0.28
    /// Sucked into the icon, the pending texts shrink to
    /// this height and move this far on their way out, their ends ahead of
    /// their middle (``Suction``). The texts are under the icon, so they go up.
    static let pullInScale: CGFloat = 0.12
    static let pendingTextPullOffset: CGFloat = -64
    /// "Open wallet" is not drawn in: it is gone this soon, before the texts.
    static let openWalletFadeDuration: TimeInterval = 0.15
    /// The icon of an outcome other than a success is squeezed to this size
    /// by the time it arrives.
    static let inhaleScale: CGFloat = 0.8
    /// On a success the icon winds down instead: it turns clockwise by
    /// ``collapseTurn`` while it shrinks to this size, a small disc...
    static let collapseScale: CGFloat = 0.26
    static let collapseTurn: Double = 360
    /// ...then, as the wave leaves, the badge bursts out to this size over
    /// ``exhaleRiseDuration`` and settles back to its own.
    static let exhaleScale: CGFloat = 1.13
    static let exhaleRiseDuration: TimeInterval = 0.11
    static let exhaleSettleResponse: TimeInterval = 0.36
    static let exhaleSettleDamping = 0.72
    /// The picture starts dissolving into the result's fill, and how long it takes.
    static let fillDelay: TimeInterval = 0.15
    static let fillDuration: TimeInterval = 0.25
    /// On a success it turns green later and faster, as the last of the
    /// winding down, so that the disc is green when it bursts out.
    static let successFillDelay: TimeInterval = 0.17
    static let successFillDuration: TimeInterval = 0.13
    /// An outcome's glyph starts showing as the wave leaves, and how long it takes.
    static var checkmarkDelay: TimeInterval { waveDelay }
    static let checkmarkDuration: TimeInterval = 0.2
    /// A success's checkmark waits for the disc to have burst out.
    static var successCheckmarkDelay: TimeInterval { waveDelay + exhaleRiseDuration }
    /// A success's ring is gone this long after the success, before the
    /// picture has turned green.
    static let ringReleaseDuration: TimeInterval = 0.15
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
        max(successFillDelay + successFillDuration, successCheckmarkDelay + checkmarkDuration)
    }

    /// The sheet's layout on a success: what moves the icon to the badge's place.
    static func gather(reduceMotion: Bool) -> Animation? {
        reduceMotion ? nil : inhale
    }

    /// The size the badge is heading for `elapsed` seconds after the success:
    /// squeezed until the wave leaves, swollen for a moment, then its own.
    static func badgeScaleTarget(at elapsed: TimeInterval) -> CGFloat {
        if elapsed < 0 { return 1 }
        if elapsed < waveDelay { return collapseScale }
        if elapsed < waveDelay + exhaleRiseDuration { return exhaleScale }
        return 1
    }

    /// The moment the badge has settled, give or take the spring's tail.
    static var exhaleEnd: TimeInterval { waveDelay + exhaleRiseDuration + exhaleSettleResponse }

    /// The inhale slows towards its end; the exhale that follows is abrupt.
    static var inhale: Animation { .timingCurve(0.16, 1, 0.3, 1, duration: gatherDuration) }
    /// The winding down of a success gathers speed towards its end.
    static var collapse: Animation { .easeIn(duration: gatherDuration) }
    /// The same curve, for what turns with the icon outside an animation.
    @available(iOS 17.0, macOS 14.0, *)
    static var collapseCurve: UnitCurve { .easeIn }
    static var exhaleRise: Animation { .easeOut(duration: exhaleRiseDuration) }
    static var exhaleSettle: Animation {
        .spring(response: exhaleSettleResponse, dampingFraction: exhaleSettleDamping)
    }

    static var ring: Animation { TimingCurve.standard.animation(duration: gatherDuration) }
    static func fill(for status: WalletStatusIconStatus?) -> Animation {
        status == .success
            ? .easeIn(duration: successFillDuration).delay(successFillDelay)
            : .easeInOut(duration: fillDuration).delay(fillDelay)
    }
    static var checkmark: Animation { .easeOut(duration: checkmarkDuration).delay(checkmarkDelay) }
    static var successCheckmark: Animation {
        .easeOut(duration: checkmarkDuration).delay(successCheckmarkDelay)
    }
    /// The ring's fading on a success; any other change brings it back with
    /// the ring's own animation.
    static func ringRelease(for status: WalletStatusIconStatus) -> Animation {
        status == .success ? .easeOut(duration: ringReleaseDuration) : ring
    }

    static func hapticDelay(reduceMotion: Bool) -> TimeInterval {
        reduceMotion ? 0 : waveDelay
    }

    /// The pending title and subtitle: on a success they are drawn up towards
    /// the icon as they fade, and on a retry they come back out of it. With
    /// Reduce Motion they are gone at once, so nothing of the old screen is
    /// seen out of place while the result fades in; on a retry they fade back in.
    static func pendingTexts(reduceMotion: Bool, ghosted: Bool = false) -> AnyTransition {
        let pulled = pulledIn(by: pendingTextPullOffset, reduceMotion: reduceMotion)
        // A copy under the shader makes the way out (``ShaderSuctionView``).
        return ghosted && !reduceMotion ? .asymmetric(insertion: pulled, removal: .identity) : pulled
    }

    /// "Open wallet" takes no part in that: it fades where it stands, out
    /// ahead of the texts and back in with them on a retry. With Reduce
    /// Motion it is gone at once.
    static func openWalletButton(reduceMotion: Bool) -> AnyTransition {
        let shown = AnyTransition.opacity.animation(
            .easeOut(duration: pendingTextFadeDuration).delay(returnDelay))
        guard !reduceMotion else { return .asymmetric(insertion: shown, removal: .identity) }
        let hidden = AnyTransition.opacity.animation(.easeOut(duration: openWalletFadeDuration))
        return .asymmetric(insertion: shown, removal: hidden)
    }

    private static func pulledIn(by offset: CGFloat, reduceMotion: Bool) -> AnyTransition {
        guard !reduceMotion else { return .asymmetric(insertion: .opacity, removal: .identity) }
        // They are sucked in: slow to leave, then faster and faster. Each
        // part fades as it reaches the icon, so the bent text is seen whole.
        let geometry = AnyTransition.modifier(
            active: SuctionModifier(progress: 1, lift: offset),
            identity: SuctionModifier(progress: 0, lift: offset))
        let moved = geometry.animation(.timingCurve(0.6, 0, 0.9, 0.45, duration: pendingTextFadeDuration))
        // And back, on a retry: they come out of the icon the way they went
        // in, with the icon's travel, fading in after `returnDelay`.
        let returned = geometry.animation(TimingCurve.standard.animation(duration: gatherDuration))
        let shown = AnyTransition.opacity.animation(
            .easeOut(duration: pendingTextFadeDuration).delay(returnDelay))
        return .asymmetric(insertion: returned.combined(with: shown), removal: moved)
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

/// The shape of a view being sucked into a point above its middle: cut into
/// vertical strips, the strips at its ends are ahead of those in its middle,
/// so the view bends into an arc around the point as it closes on it.
enum Suction {
    /// A strip at the very end is this many times farther along than one in
    /// the middle, plus one.
    static let lead: Double = 1.6
    /// The view has lost this part of its width by the time it is gone.
    static let narrowing: CGFloat = 0.8
    /// Through the shader, the content also swirls round the point: by this
    /// angle at the point itself, less the farther from it.
    static let twist: Double = 1.2
    static let swirlRadius: CGFloat = 46
    /// How far outside the content the shader draws, besides the way up:
    /// the content goes round the point.
    static let shaderMargin: CGFloat = 200

    /// The package's compiled shaders. An Xcode build has them; a build with
    /// `swift build` does not compile Metal sources, and strips are used.
    @available(iOS 17.0, macOS 14.0, *)
    static let shaderLibrary: ShaderLibrary? = {
        Bundle.module.url(forResource: "default", withExtension: "metallib") == nil
            ? nil : ShaderLibrary.bundle(.module)
    }()

    /// Whether the shader draws the suction here.
    static var usesShader: Bool {
        if #available(iOS 17.0, macOS 14.0, *) { return shaderLibrary != nil }
        return false
    }

    @available(iOS 17.0, macOS 14.0, *)
    static func shader(_ library: ShaderLibrary, lift: CGFloat, progress: Double, turn: Double = 0) -> Shader {
        library.tcSuction(
            .boundingRect,
            .float(lift),
            .float(progress),
            .float(lead),
            .float(narrowing),
            .float(twist),
            .float(swirlRadius),
            .float(turn))
    }

    /// The way made after this part of its time: slow to leave, then faster.
    static func eased(_ time: Double) -> Double {
        let t = min(1, max(0, time))
        return t * t
    }

    /// The widest a strip may be, and the most strips a view is cut into.
    static let stripWidth: CGFloat = 5
    static let maxStrips = 56

    static func stripCount(width: CGFloat) -> Int {
        guard width > 0 else { return 1 }
        return min(maxStrips, max(1, Int((width / stripWidth).rounded(.up))))
    }

    /// How far along a strip is when the whole view is at `progress`.
    /// `distance` is the strip's distance from the middle: 0 there, 1 at an end.
    static func localProgress(_ progress: Double, distance: Double) -> Double {
        min(1, max(0, progress) * (1 + lead * distance * distance))
    }

    /// A strip dissolves over the last part of its own way.
    static func opacity(localProgress: Double) -> Double {
        1 - localProgress * localProgress
    }
}

/// Draws its content as ``Suction`` shapes it. At rest the content is itself.
struct SuctionModifier: ViewModifier, Animatable {
    /// 0, the content in its place; 1, all of it gone into the point.
    var progress: Double
    /// Where the point is: this far from the content's top.
    let lift: CGFloat

    nonisolated var animatableData: Double {
        get { progress }
        set { progress = newValue }
    }

    func body(content: Content) -> some View {
        content
            .opacity(progress > 0 ? 0 : 1)
            // Hidden at once: the strips take its place.
            .animation(nil, value: progress > 0)
            .overlay {
                if progress > 0 {
                    GeometryReader { proxy in
                        strips(of: content, size: proxy.size)
                    }
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
                    // In its place at once, as the content is hidden.
                    .transition(.identity)
                }
            }
    }

    private func strips(of content: Content, size: CGSize) -> some View {
        let count = Suction.stripCount(width: size.width)
        // The whole view narrows towards the point as it goes.
        let narrowing = 1 - Suction.narrowing * CGFloat(min(1, max(0, progress)))
        return ZStack(alignment: .topLeading) {
            ForEach(0..<count, id: \.self) { index in
                let from = CGFloat(index) / CGFloat(count)
                let to = CGFloat(index + 1) / CGFloat(count)
                let middle = (from + to) / 2
                let local = Suction.localProgress(progress, distance: Double(abs(middle - 0.5) * 2))
                content
                    .frame(width: size.width, height: size.height)
                    .clipShape(SuctionStrip(from: from, to: to))
                    .scaleEffect(x: narrowing,
                                 y: 1 - (1 - SuccessMorph.pullInScale) * CGFloat(local),
                                 anchor: UnitPoint(x: middle, y: 0))
                    .offset(x: (0.5 - middle) * size.width * (1 - narrowing),
                            y: lift * CGFloat(local))
                    .opacity(Suction.opacity(localProgress: local))
            }
        }
        // Each frame is drawn as computed: `progress` is what is animated.
        .transaction { $0.animation = nil }
    }
}

/// A copy of a view on its way into the point, drawn through the `tcSuction`
/// shader: bent pixel by pixel, and swirling as it nears the point. It times
/// itself from `start`, since a view under a layer effect is not animated
/// out by a transition.
@available(iOS 17.0, macOS 14.0, *)
struct ShaderSuctionView<Content: View>: View {
    let start: Date
    let duration: TimeInterval
    /// Where the point is: this far from the content's top.
    let lift: CGFloat
    /// The content goes round the point with the icon's own winding down:
    /// by this angle, in degrees, clockwise, over `turnDuration` on `turnCurve`.
    var turn: Double = 0
    var turnDuration: TimeInterval = 1
    var turnCurve: UnitCurve = .linear
    let library: ShaderLibrary
    @ViewBuilder var content: Content

    var body: some View {
        TimelineView(.animation) { timeline in
            let elapsed = timeline.date.timeIntervalSince(start)
            let way = Suction.eased(elapsed / duration)
            let turned = turn * .pi / 180 * turnCurve.value(at: min(1, max(0, elapsed / turnDuration)))
            content.layerEffect(
                Suction.shader(library, lift: lift, progress: way, turn: turned),
                // The effect reaches outside the content: up to the point, and round it.
                maxSampleOffset: CGSize(width: Suction.shaderMargin, height: -lift + Suction.shaderMargin))
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// A speck under the suction shader, so that the shader is compiled when the
/// sheet shows and not in the middle of the texts' way out.
struct SuctionWarmUp: View {
    var body: some View {
        if #available(iOS 17.0, macOS 14.0, *), let library = Suction.shaderLibrary {
            Color.black.opacity(0.01)
                .frame(width: 1, height: 1)
                .layerEffect(Suction.shader(library, lift: -1, progress: 0.5), maxSampleOffset: .zero)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
    }
}

/// A vertical strip of a rectangle, between two fractions of its width.
private struct SuctionStrip: Shape {
    let from: CGFloat
    let to: CGFloat

    func path(in rect: CGRect) -> Path {
        Path(CGRect(x: rect.minX + rect.width * from, y: rect.minY,
                    width: rect.width * (to - from), height: rect.height))
    }
}
