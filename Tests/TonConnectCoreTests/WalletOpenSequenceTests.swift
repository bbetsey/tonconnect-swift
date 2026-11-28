import Foundation
import Testing
@testable import TonConnectCore

/// The direct-first open as pure logic: the open itself is a scripted fake, so
/// no test here ever opens a URL.
struct WalletOpenSequenceTests {

    /// Records every attempt and answers it with the next scripted result.
    private final class ScriptedOpen {
        private var results: [Bool]
        private(set) var attempts: [WalletOpenAttempt] = []

        init(results: [Bool]) { self.results = results }

        func open(_ attempt: WalletOpenAttempt, _ completion: @escaping (Bool) -> Void) {
            attempts.append(attempt)
            completion(results.isEmpty ? false : results.removeFirst())
        }
    }

    private func run(_ link: String, results: [Bool]) throws -> [WalletOpenAttempt] {
        let url = try #require(URL(string: link))
        let script = ScriptedOpen(results: results)
        WalletOpenSequence.run(WalletOpenSequence.attempts(for: url), open: script.open)
        return script.attempts
    }

    private func attempt(_ link: String, universalLinksOnly: Bool) throws -> WalletOpenAttempt {
        WalletOpenAttempt(url: try #require(URL(string: link)), universalLinksOnly: universalLinksOnly)
    }

    private let telegramLink = "https://t.me/sendgrams?startapp=tonconnect-ret__back"
    private let telegramSchemeLink = "tg://sendgrams?startapp=tonconnect-ret__back"
    private let regularLink = "https://app.tonkeeper.com/ton-connect?v=2&ret=back"

    // MARK: - attempts

    @Test func testAttemptsForTelegramLinkAreUniversalThenTelegramSchemeThenPlain() throws {
        let url = try #require(URL(string: telegramLink))
        #expect(WalletOpenSequence.attempts(for: url) == [
            try attempt(telegramLink, universalLinksOnly: true),
            try attempt(telegramSchemeLink, universalLinksOnly: false),
            try attempt(telegramLink, universalLinksOnly: false),
        ])
    }

    @Test func testAttemptsForRegularLinkAreUniversalThenPlain() throws {
        let url = try #require(URL(string: regularLink))
        #expect(WalletOpenSequence.attempts(for: url) == [
            try attempt(regularLink, universalLinksOnly: true),
            try attempt(regularLink, universalLinksOnly: false),
        ])
    }

    @Test func testAttemptsForCustomSchemeLinkArePlainOnly() throws {
        let url = try #require(URL(string: "tonkeeper-tc://?v=2"))
        #expect(WalletOpenSequence.attempts(for: url) == [
            try attempt("tonkeeper-tc://?v=2", universalLinksOnly: false),
        ])
    }

    @Test func testAttemptsForTMELinkWithoutSchemeFormAreUniversalThenPlain() throws {
        let link = "https://t.me/+AbCdEf"
        let url = try #require(URL(string: link))
        #expect(WalletOpenSequence.attempts(for: url) == [
            try attempt(link, universalLinksOnly: true),
            try attempt(link, universalLinksOnly: false),
        ])
    }

    // MARK: - run

    @Test func testRunStopsAfterUniversalLinkOpensDirectly() throws {
        #expect(try run(telegramLink, results: [true]) == [
            try attempt(telegramLink, universalLinksOnly: true),
        ])
    }

    @Test func testRunFallsBackToTelegramSchemeWhenUniversalLinkFails() throws {
        #expect(try run(telegramLink, results: [false, true]) == [
            try attempt(telegramLink, universalLinksOnly: true),
            try attempt(telegramSchemeLink, universalLinksOnly: false),
        ])
    }

    @Test func testRunOpensPlainLinkWhenUniversalAndTelegramSchemeBothFail() throws {
        #expect(try run(telegramLink, results: [false, false, false]) == [
            try attempt(telegramLink, universalLinksOnly: true),
            try attempt(telegramSchemeLink, universalLinksOnly: false),
            try attempt(telegramLink, universalLinksOnly: false),
        ])
    }

    @Test func testRunForRegularLinkOpensPlainWhenUniversalLinkFails() throws {
        #expect(try run(regularLink, results: [false, false]) == [
            try attempt(regularLink, universalLinksOnly: true),
            try attempt(regularLink, universalLinksOnly: false),
        ])
    }

    @Test func testRunForRegularLinkStopsAfterUniversalLinkOpens() throws {
        #expect(try run(regularLink, results: [true]) == [
            try attempt(regularLink, universalLinksOnly: true),
        ])
    }

    @Test func testRunWithNoAttemptsOpensNothing() {
        let script = ScriptedOpen(results: [])
        WalletOpenSequence.run([], open: script.open)
        #expect(script.attempts.isEmpty)
    }

    /// The first open happens inside `run` itself — still within the user's
    /// gesture — and a later one only once the previous completion reported.
    @Test func testRunOpensFirstAttemptSynchronouslyAndWaitsForItsCompletion() throws {
        let url = try #require(URL(string: telegramLink))
        var attempts: [WalletOpenAttempt] = []
        var pending: ((Bool) -> Void)?
        WalletOpenSequence.run(WalletOpenSequence.attempts(for: url)) { attempt, completion in
            attempts.append(attempt)
            pending = completion
        }
        #expect(attempts.count == 1)
        pending?(false)
        #expect(attempts.count == 2)
        #expect(attempts.last == (try attempt(telegramSchemeLink, universalLinksOnly: false)))
    }
}
