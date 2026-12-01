import SwiftUI
import Testing
@testable import TonConnectUI

/// The colours each look puts on the sheets: `@tonconnect/ui`'s for the
/// classic look (systems before 26), the system's — `nil` — for Liquid Glass.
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

    @Test func testCurrentLookFollowsTheSystemVersion() {
        if #available(iOS 26.0, macOS 26.0, *) {
            #expect(SurfaceLook.current == .liquidGlass)
        } else {
            #expect(SurfaceLook.current == .classic)
        }
    }
}
