import Foundation
#if canImport(UIKit)
import UIKit
import os
#endif

/// The wallet-opening abstraction — injected for testability.
public protocol WalletOpener: Sendable {
    func open(_ url: URL)
}

/// One `open` of a wallet link: the URL and whether iOS may only hand it to an
/// installed app as a universal link (`.universalLinksOnly`), never to Safari.
package struct WalletOpenAttempt: Equatable, Sendable {
    package let url: URL
    package let universalLinksOnly: Bool

    package init(url: URL, universalLinksOnly: Bool) {
        self.url = url
        self.universalLinksOnly = universalLinksOnly
    }
}

/// Opening a wallet directly, without a browser hop, wherever iOS allows it —
/// with the plain open the package always did as the last resort.
///
/// For an http(s) link:
/// 1. the link as a universal link only — opens the wallet app if it claims
///    the link, and reports false without touching Safari if it does not;
/// 2. for a t.me link, its `tg://` form (`WalletLink.telegramSchemeLink(for:)`)
///    — reports false when Telegram is not installed;
/// 3. the link opened plainly, exactly as before: Safari, then whatever the
///    page hands on to.
///
/// Any other link (a custom scheme) is opened plainly, as before.
/// Each step starts only after the previous one reported false; nothing here
/// asks `canOpenURL`, so the host app declares nothing in its Info.plist.
///
/// Pure logic: the actual open is injected, so tests script its results and
/// never open a URL.
package enum WalletOpenSequence {

    package static func attempts(for url: URL) -> [WalletOpenAttempt] {
        let plain = WalletOpenAttempt(url: url, universalLinksOnly: false)
        guard let scheme = url.scheme?.lowercased(), scheme == "https" || scheme == "http" else {
            return [plain]
        }
        var attempts = [WalletOpenAttempt(url: url, universalLinksOnly: true)]
        if WalletLink.isTelegram(url), let telegram = WalletLink.telegramSchemeLink(for: url) {
            attempts.append(WalletOpenAttempt(url: telegram, universalLinksOnly: false))
        }
        attempts.append(plain)
        return attempts
    }

    /// Runs `attempts` in order through `open`, moving on only when an attempt
    /// reports false. The first `open` happens synchronously inside this call
    /// (still within the user's gesture); later ones from the previous
    /// attempt's completion. The last attempt's result ends the run either way.
    package static func run(_ attempts: [WalletOpenAttempt],
                            open: @escaping (WalletOpenAttempt, @escaping (Bool) -> Void) -> Void) {
        guard let first = attempts.first else { return }
        let rest = Array(attempts.dropFirst())
        open(first) { opened in
            guard !opened, !rest.isEmpty else { return }
            run(rest, open: open)
        }
    }
}

#if canImport(UIKit)
/// The production opener. Deliberately the completion-handler overload, NOT async —
/// the async variant would insert an await between the gesture and open(), and iOS
/// would refuse to open the wallet.
///
/// An http(s) link is tried first as a universal link only, then — for a t.me
/// link — in Telegram's `tg://` form, and only then opened plainly, which may
/// go through Safari. Any other link is opened plainly.
public struct SystemWalletOpener: WalletOpener {
    private static let log = Logger(subsystem: "tonconnect-swift", category: "WalletOpener")

    public init() {}
    public func open(_ url: URL) {
        // UIApplication.open is a main-thread-only API (flagged by the Main Thread Checker).
        // The completion-handler overload, no await; every later step runs from a
        // completion, which UIKit calls on the main thread.
        if Thread.isMainThread {
            Self.openDirectFirst(url)
        } else {
            DispatchQueue.main.async { Self.openDirectFirst(url) }
        }
    }

    private static func openDirectFirst(_ url: URL) {
        WalletOpenSequence.run(WalletOpenSequence.attempts(for: url)) { attempt, completion in
            let options: [UIApplication.OpenExternalURLOptionsKey: Any] =
                attempt.universalLinksOnly ? [.universalLinksOnly: true] : [:]
            UIApplication.shared.open(attempt.url, options: options) { opened in
                // Which form opened the wallet, for a debugger or `log stream`.
                // The full link stays private: it carries the session's public id.
                log.notice("""
                    open universalLinksOnly=\(attempt.universalLinksOnly, privacy: .public) \
                    \(attempt.url.scheme ?? "", privacy: .public)://\(attempt.url.host ?? "", privacy: .public)\
                    \(attempt.url.path, privacy: .public) → \(opened, privacy: .public) \
                    (\(attempt.url.absoluteString, privacy: .private))
                    """)
                completion(opened)
            }
        }
    }
}
#endif
