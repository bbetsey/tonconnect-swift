import Foundation

/// Which operation is currently in flight.
public enum OperationKind: Equatable, Sendable {
    case sendTransaction
    case signData
}

/// The observable send/sign operation state, which the operation sheet shows.
public enum OperationState: Equatable, Sendable {
    case pending(kind: OperationKind)
    case success(kind: OperationKind)
    case walletDeclined(message: String) // neutral, no retry
    case networkProblem(message: String) // an error, with retry
    /// The request reached the wallet and the wallet refused to carry it out
    /// (a malformed payload, an unsupported method). An error, but without a
    /// retry: the same request would be refused again.
    case walletError(message: String)

    /// Maps a thrown engine error into a visual outcome.
    public static func failure(from error: Error) -> OperationState {
        guard let tc = error as? TonConnectError else {
            return .networkProblem(message: String(describing: error))
        }
        switch tc {
        case .walletDeclined(_, let message):
            return .walletDeclined(message: message)
        case .network(let message):
            return .networkProblem(message: message)
        case .timeout:
            // Shown as a network problem, with a Retry: the request may succeed
            // the second time.
            return .networkProblem(message: tc.errorDescription ?? "the wallet did not answer in time")
        case .internalError(let message):
            return .networkProblem(message: message)
        case .decodeFailure(let message):
            return .networkProblem(message: message)
        case .storageFailure(let status):
            return .networkProblem(message: "storage error (OSStatus \(status))")
        }
    }

    /// Maps a WalletResponse.error (RPC level); a wallet rejection also arrives this way.
    ///
    /// A rejection counts as declined when the code is `userDeclined` or the
    /// message reads as a decline: some wallets (Telegram Wallet) reject with
    /// code 1 (BAD_REQUEST) and "Wallet declined the request". Anything else is
    /// a `walletError`. The raw response keeps the code the wallet sent.
    public static func failure(fromWalletResponseError code: RPCErrorCode, message: String = "") -> OperationState {
        if code == .userDeclined || readsAsDecline(message) {
            return .walletDeclined(message: message)
        }
        return .walletError(message: message)
    }

    /// Whether the wallet's message says the user refused: a case-insensitive
    /// substring match on "declin", "reject" or "cancel", since the wording
    /// varies between wallets ("Wallet declined the request", "User rejected",
    /// "Canceled by user").
    private static func readsAsDecline(_ message: String) -> Bool {
        let text = message.lowercased()
        return ["declin", "reject", "cancel"].contains { text.contains($0) }
    }
}
