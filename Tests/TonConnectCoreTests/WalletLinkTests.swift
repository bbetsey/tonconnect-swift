import Foundation
import Testing
@testable import TonConnectCore

/// Link building for the two wallet families. The expectations are written
/// against the SDK sources (url.ts / universal-link.ts / url-strategy-helpers.ts),
/// not against what we assumed the wallets accept — bug 8 was exactly that
/// mistake, and the fixtures agreed with it.
struct WalletLinkTests {

    // MARK: - family test

    @Test func testIsTelegramRecognizesTMEHostAndTGScheme() {
        #expect(WalletLink.isTelegram("https://t.me/wallet?attach=wallet"))
        #expect(WalletLink.isTelegram("tg://resolve?domain=wallet"))
        #expect(!WalletLink.isTelegram("https://app.tonkeeper.com/ton-connect"))
    }

    // MARK: - Telegram transport

    @Test func testConvertToDirectLinkDropsAttachAndAppendsStart() throws {
        var components = try #require(URLComponents(string: "https://t.me/wallet?attach=wallet"))
        WalletLink.convertToDirectLink(&components)
        #expect(components.url?.absoluteString == "https://t.me/wallet/start")
    }

    @Test func testConvertToDirectLinkLeavesLinkWithoutAttachAlone() throws {
        var components = try #require(URLComponents(string: "https://t.me/wallet/start"))
        WalletLink.convertToDirectLink(&components)
        #expect(components.url?.absoluteString == "https://t.me/wallet/start")
    }

    @Test func testEncodeTelegramParametersAppliesSubstitutionsInOrder() {
        // . - _ are protected first, then & and = become the separators,
        // and only then every surviving % turns into the -- marker.
        #expect(WalletLink.encodeTelegramParameters("v=2&id=a.b-c_d")
                == "v__2-id__a--2Eb--2Dc--5Fd")
    }

    // MARK: - Telegram scheme form

    private func telegramSchemeLink(_ link: String) throws -> String? {
        WalletLink.telegramSchemeLink(for: try #require(URL(string: link)))?.absoluteString
    }

    @Test func testTelegramSchemeLinkForBotLinkResolvesDomain() throws {
        #expect(try telegramSchemeLink("https://t.me/walt?startapp=tonconnect-v__2")
                == "tg://resolve?domain=walt&startapp=tonconnect-v__2")
    }

    @Test func testTelegramSchemeLinkForBotWithShortNameAddsAppname() throws {
        #expect(try telegramSchemeLink("https://t.me/SociaWalletBot/main?startapp=tonconnect-v__2")
                == "tg://resolve?domain=SociaWalletBot&appname=main&startapp=tonconnect-v__2")
    }

    @Test func testTelegramSchemeLinkForSendgramsUsesItsOwnPath() throws {
        #expect(try telegramSchemeLink("https://t.me/sendgrams?startapp=tonconnect-ret__back")
                == "tg://sendgrams?startapp=tonconnect-ret__back")
    }

    @Test func testTelegramSchemeLinkForSendgramsWithoutQueryHasNoQuery() throws {
        #expect(try telegramSchemeLink("https://t.me/sendgrams") == "tg://sendgrams")
    }

    @Test func testTelegramSchemeLinkForSendgramsWithSubpathGivesNil() throws {
        #expect(try telegramSchemeLink("https://t.me/sendgrams/start?startapp=x") == nil)
    }

    /// The registry's `?attach=wallet` link, after the same conversion the
    /// engines and the wake link apply before opening it.
    @Test func testTelegramSchemeLinkAfterDirectLinkConversionNamesStartApp() throws {
        var components = try #require(URLComponents(string: "https://t.me/walt?attach=wallet"))
        WalletLink.convertToDirectLink(&components)
        let direct = try #require(components.url)
        let wake = WalletLink.appendingReturnStrategy("back", to: direct)
        #expect(WalletLink.telegramSchemeLink(for: wake)?.absoluteString
                == "tg://resolve?domain=walt&appname=start&startapp=tonconnect-ret__back")
    }

    @Test func testTelegramSchemeLinkKeepsEveryQueryItemInOrder() throws {
        #expect(try telegramSchemeLink("https://t.me/walt/start?mode=compact&startapp=abc&x=1")
                == "tg://resolve?domain=walt&appname=start&mode=compact&startapp=abc&x=1")
    }

    @Test func testTelegramSchemeLinkKeepsPercentEncodedStartappByteForByte() throws {
        #expect(try telegramSchemeLink("https://t.me/walt/start?startapp=a%2Db%20c")
                == "tg://resolve?domain=walt&appname=start&startapp=a%2Db%20c")
    }

    @Test func testTelegramSchemeLinkAcceptsUppercaseHostAndTrailingSlash() throws {
        #expect(try telegramSchemeLink("HTTPS://T.ME/walt/?startapp=x")
                == "tg://resolve?domain=walt&startapp=x")
    }

    @Test func testTelegramSchemeLinkForNonTelegramLinksGivesNil() throws {
        #expect(try telegramSchemeLink("https://app.tonkeeper.com/ton-connect?v=2") == nil)
        #expect(try telegramSchemeLink("tonkeeper-tc://?v=2") == nil)
        #expect(try telegramSchemeLink("tg://resolve?domain=walt") == nil)
        #expect(try telegramSchemeLink("https://telegram.me/walt?startapp=x") == nil)
        #expect(try telegramSchemeLink("https://t.me.evil.example/walt?startapp=x") == nil)
    }

    @Test func testTelegramSchemeLinkForUnsupportedTMEPathsGivesNil() throws {
        #expect(try telegramSchemeLink("https://t.me") == nil)
        #expect(try telegramSchemeLink("https://t.me/") == nil)
        #expect(try telegramSchemeLink("https://t.me/+AbCdEf") == nil)
        #expect(try telegramSchemeLink("https://t.me/a/b/c") == nil)
        #expect(try telegramSchemeLink("https://t.me/wa%20lt") == nil)
    }

    // MARK: - return strategy

    @Test func testAppendingReturnStrategyOnRegularLinkAddsRetQueryItem() throws {
        let url = try #require(URL(string: "https://app.tonkeeper.com/ton-connect"))
        #expect(WalletLink.appendingReturnStrategy("back", to: url).absoluteString
                == "https://app.tonkeeper.com/ton-connect?ret=back")
    }

    @Test func testAppendingReturnStrategyOnTelegramLinkRidesInsideStartapp() throws {
        let url = try #require(URL(string: "https://t.me/wallet/start?startapp=tonconnect-v__2"))
        #expect(WalletLink.appendingReturnStrategy("back", to: url).absoluteString
                == "https://t.me/wallet/start?startapp=tonconnect-v__2-ret__back")
    }

    @Test func testAppendingReturnStrategyOnTelegramLinkWithoutPayloadAddsBareStartapp() throws {
        let url = try #require(URL(string: "https://t.me/wallet/start"))
        #expect(WalletLink.appendingReturnStrategy("back", to: url).absoluteString
                == "https://t.me/wallet/start?startapp=tonconnect-ret__back")
    }

    /// A custom return URL rides inside startapp percent-encoded first: raw `:`
    /// `/` `?` are outside the startapp alphabet, and a raw `&` — `-` on the
    /// wire, `&` again in the wallet — would cut the URL into two parameters.
    @Test func testAppendingCustomReturnURLOnTelegramLinkPercentEncodesItFirst() throws {
        let url = try #require(URL(string: "https://t.me/wallet/start?startapp=tonconnect-v__2"))
        let result = WalletLink.appendingReturnStrategy("myapp://cb?x=1&y=2", to: url)
        let startapp = try #require(URLComponents(url: result, resolvingAgainstBaseURL: false)?
            .queryItems?.first { $0.name == "startapp" }?.value)
        #expect(startapp == "tonconnect-v__2-ret__myapp--3A--2F--2Fcb--3Fx--3D1--26y--3D2")
        #expect(!startapp.contains(where: { ":/?&".contains($0) }))
    }
}
