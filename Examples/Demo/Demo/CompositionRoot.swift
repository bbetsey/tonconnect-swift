import TonConnectCore   // the TonConnect facade, Account and the protocol types
import TonConnectUI     // TonConnectButton, tonConnectOperationSheet
import TonConnectSDK    // convenience init(manifestUrl:) — builds the default engine

@MainActor
enum CompositionRoot {
    static let manifestUrl = "https://bbetsey.github.io/tc-m/demo.json"
    static func makeTonConnect() -> TonConnect {
        #if DEBUG
        // A debug build launched with `-previewEngine` runs on the toy engine
        // from Previews.swift instead; nothing of this is in a release build.
        if let preview = makePreviewTonConnectIfRequested() { return preview }
        #endif
        // `try!` is safe here: `TonConnect(manifestUrl:)` does not currently throw.
        return try! TonConnect(manifestUrl: manifestUrl)
    }
}
