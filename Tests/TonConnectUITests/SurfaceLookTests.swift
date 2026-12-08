import SwiftUI
import Testing
@testable import TonConnectUI

/// The colours each look puts on the sheets — `@tonconnect/ui`'s for the
/// classic look, the system's (`nil`) for Liquid Glass — and how the look is
/// chosen from the app's `TonConnectLook` and the system.
struct SurfaceLookTests {

    // MARK: - classic: upstream's colours

    @Test func testClassicSheetIsUpstreamBackground() {
        #expect(TCPalette.sheetHex(.classic, .dark) == 0x1D2633)
        #expect(TCPalette.sheetHex(.classic, .light) == 0xFFFFFF)
    }

    @Test func testClassicSecondaryTextIsUpstreamTextSecondary() {
        #expect(TCPalette.secondaryTextHex(.classic, .dark) == 0x93A5B8)
        #expect(TCPalette.secondaryTextHex(.classic, .light) == 0x5E6A77)
    }

    @Test func testClassicToggleIconRingIsUpstreamRing() {
        #expect(TCPalette.toggleIconRingHex(.classic, .dark) == 0x2E3846)
        #expect(TCPalette.toggleIconRingHex(.classic, .light) == 0xFFFFFF)
    }

    // MARK: - liquid glass: the system's

    @Test func testLiquidGlassLeavesEveryColourToTheSystem() {
        for scheme in [ColorScheme.light, .dark] {
            #expect(TCPalette.sheetHex(.liquidGlass, scheme) == nil)
            #expect(TCPalette.secondaryTextHex(.liquidGlass, scheme) == nil)
            #expect(TCPalette.toggleIconRingHex(.liquidGlass, scheme) == nil)
        }
    }

    // MARK: - the decision

    @Test func testClassicLookIsClassicWithOrWithoutLiquidGlass() {
        #expect(SurfaceLook.resolve(.classic, systemHasLiquidGlass: true) == .classic)
        #expect(SurfaceLook.resolve(.classic, systemHasLiquidGlass: false) == .classic)
    }

    @Test func testLiquidGlassLookIsLiquidGlassWhereTheSystemHasIt() {
        #expect(SurfaceLook.resolve(.liquidGlass, systemHasLiquidGlass: true) == .liquidGlass)
    }

    @Test func testLiquidGlassLookIsClassicWhereTheSystemLacksLiquidGlass() {
        #expect(SurfaceLook.resolve(.liquidGlass, systemHasLiquidGlass: false) == .classic)
    }

    // MARK: - the environment

    @Test func testEnvironmentLookDefaultsToLiquidGlass() {
        #expect(EnvironmentValues().tonConnectLook == .liquidGlass)
    }

    @Test func testEnvironmentSurfaceLookFollowsTheSystemByDefault() {
        let expected = SurfaceLook.resolve(.liquidGlass, systemHasLiquidGlass: SurfaceLook.systemHasLiquidGlass)
        #expect(EnvironmentValues().tcSurfaceLook == expected)
    }

    @Test func testEnvironmentSurfaceLookIsClassicWhenTheAppAsksForClassic() {
        var environment = EnvironmentValues()
        environment.tonConnectLook = .classic
        #expect(environment.tcSurfaceLook == .classic)
    }

    // MARK: - the outcome animation

    @Test func testEnvironmentOutcomeAnimationDefaultsToPlain() {
        #expect(EnvironmentValues().tonConnectOutcomeAnimation == .plain)
        #expect(EnvironmentValues().tcPlainOutcome)
    }

    @Test func testExpressiveOutcomeAnimationMovesUnlessReduceMotionIsOn() {
        #expect(!OutcomeMotionChoice.isPlain(.expressive, reduceMotion: false))
        #expect(OutcomeMotionChoice.isPlain(.expressive, reduceMotion: true))
    }

    @Test func testPlainOutcomeAnimationIsPlainWithOrWithoutReduceMotion() {
        #expect(OutcomeMotionChoice.isPlain(.plain, reduceMotion: false))
        #expect(OutcomeMotionChoice.isPlain(.plain, reduceMotion: true))
    }
}
