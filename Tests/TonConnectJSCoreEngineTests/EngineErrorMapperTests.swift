import Foundation
import JavaScriptCore
import Testing
import TonConnectCore
@testable import TonConnectJSCoreEngine

/// EngineErrorMapper classifies the text of a JS error. The strings below are
/// the ones the vendored @tonconnect/sdk 5.1.0 produced against the fake bridge:
/// `String(error)` is `<ClassName>: [TON_CONNECT_SDK_ERROR] <ClassName>: <info>\n<wallet message>`.
/// 4.0.0 printed `Error: [TON_CONNECT_SDK_ERROR] _<ClassName>: ...` for the same
/// situations, and mapped them to the same TonConnectError cases.
struct EngineErrorMapperTests {

    // MARK: - wallet rejections

    @Test func testClassifyMessageMapsConnectUserRejectionToWalletDeclined300() {
        let message = "UserRejectsError: [TON_CONNECT_SDK_ERROR] UserRejectsError: User rejects the action in the wallet.\nUser declined"
        #expect(EngineErrorMapper.classifyMessage(message) == .walletDeclined(code: 300, message: message))
    }

    @Test func testMapJSExceptionWithRPCUserRejectionReturnsWalletDeclined300() {
        // sendTransaction and signData reject with the same class and format.
        let message = "UserRejectsError: [TON_CONNECT_SDK_ERROR] UserRejectsError: User rejects the action in the wallet.\nUser declined the transaction"
        #expect(EngineErrorMapper.map(JSBridgeError.jsException(message: message))
                == .walletDeclined(code: 300, message: message))
    }

    // MARK: - other wallet error codes stay internal, as before

    @Test(arguments: [
        "BadRequestError: [TON_CONNECT_SDK_ERROR] BadRequestError: Request to the wallet contains errors.\nBad request",
        "UnknownAppError: [TON_CONNECT_SDK_ERROR] UnknownAppError: App tries to send rpc request to the injected wallet while not connected.\nUnknown app",
        "MethodNotSupportedError: [TON_CONNECT_SDK_ERROR] MethodNotSupportedError: Wallet does not support the requested method.\nMethod not supported",
        "UnknownError: [TON_CONNECT_SDK_ERROR] UnknownError\nUnknown error",
    ])
    func testClassifyMessageMapsWalletErrorWithNonRejectionCodeToInternalError(message: String) {
        #expect(EngineErrorMapper.classifyMessage(message) == .internalError(message: message))
    }

    // MARK: - transport

    @Test func testClassifyMessageMapsAbortedBridgeSendToInternalError() {
        // A failing POST /message is retried until the call is aborted; the
        // rejection then carries the abort, not the transport failure.
        let message = "TonConnectError: [TON_CONNECT_SDK_ERROR] TonConnectError\nAborted after attempts 2"
        #expect(EngineErrorMapper.classifyMessage(message) == .internalError(message: message))
    }

    @Test func testClassifyMessageMapsFetchPolyfillFailureToNetwork() {
        // FetchPolyfill's own rejection text for a URLSession error, not an SDK string.
        let message = "Error: fetch failed: The Internet connection appears to be offline."
        #expect(EngineErrorMapper.classifyMessage(message) == .network(message: message))
    }

    // MARK: - the format, as the bundled SDK prints it

    /// Builds the SDK's own error classes inside the bundle and classifies their
    /// String(): guards the mapper against a future SDK changing the format.
    @Test func testClassifyMessageOnBundledSDKErrorClassesKeepsMapping() throws {
        let bridge = JSCoreBridge()
        try bridge.loadBundle()
        func string(of className: String) -> String {
            bridge.perform { ctx in
                ctx.evaluateScript("String(new TonConnectSDK.\(className)('wallet message'))")?.toString() ?? ""
            }
        }
        let rejection = string(of: "UserRejectsError")
        #expect(EngineErrorMapper.classifyMessage(rejection) == .walletDeclined(code: 300, message: rejection))
        for className in ["BadRequestError", "UnknownAppError", "MethodNotSupportedError", "UnknownError"] {
            let message = string(of: className)
            #expect(message.hasPrefix("\(className): [TON_CONNECT_SDK_ERROR] \(className)"))
            #expect(EngineErrorMapper.classifyMessage(message) == .internalError(message: message))
        }
        #expect(bridge.lastException == nil)
    }
}
