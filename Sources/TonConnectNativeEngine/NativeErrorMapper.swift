import Foundation
import TonConnectCore

/// Translates errors at the NativeEngine boundary into TonConnectError:
///  - a TonConnectError → unchanged
///  - a crypto failure (SessionCryptoError) → .internalError
///  - a URLError (network, timeout) → .network
///  - everything else (DecodingError, corrupt JSON) → .internalError
/// Never lets SessionCryptoError/URLError/DecodingError escape.
///
/// A wallet rejection is not parsed from text: WalletResponse.error carries a
/// typed RPCErrorCode, mapped via walletDeclined(code:message:).
enum NativeErrorMapper {
    static func map(_ error: Error) -> TonConnectError {
        if let tonConnectError = error as? TonConnectError { return tonConnectError } // already typed
        if let cryptoError = error as? SessionCryptoError {
            return .internalError(message: "session crypto: \(cryptoError)")
        }
        if let urlError = error as? URLError { return .network(message: describe(urlError)) }
        return .internalError(message: describe(error))
    }

    /// The error's code and localized description, without the NSError dump:
    /// a URLError's userInfo carries the failing URL, which for a bridge POST
    /// holds the session's client_id, the wallet's key and the bridge host.
    static func describe(_ error: Error) -> String {
        if let urlError = error as? URLError {
            return "URLError \(urlError.code.rawValue): \(urlError.localizedDescription)"
        }
        let nsError = error as NSError
        if nsError.userInfo.isEmpty { return String(describing: error) } // a plain Swift error prints its case
        return "\(nsError.domain) \(nsError.code): \(nsError.localizedDescription)"
    }

    /// A separate entry point for a typed wallet rejection (RPCErrorCode 300 = userDeclined).
    static func walletDeclined(code: Int, message: String) -> TonConnectError {
        .walletDeclined(code: code, message: message)
    }
}
