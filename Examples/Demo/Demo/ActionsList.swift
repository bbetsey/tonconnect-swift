import SwiftUI
import TonConnectCore

/// The four operations — the part of the demo that shows how to call the SDK.
/// Each one waits for the wallet's answer and writes it to the results log;
/// the operation sheet (attached at the root) narrates it meanwhile. A Retry
/// from the sheet answers on `operationResults`, and is logged from there.
struct ActionsList: View {
    @ObservedObject var tonConnect: TonConnect
    @ObservedObject var log: ResultsLog

    private enum Action: String, CaseIterable, Identifiable {
        case send = "Send transaction"
        case signText = "Sign text"
        case signBinary = "Sign binary"
        case signCell = "Sign cell"

        var id: String { rawValue }
    }

    // Presets instead of input fields: every operation is one tap, and what it
    // will send is shown read-only. An example should demonstrate the SDK, not a
    // form validator.
    private let amountTON = "0.01"
    private let signTextPreset = "Hello from TonConnect Demo"
    private let signBinaryPreset = "Binary demo payload"
    // A fixed cell preset whose round-trip is verified: it decodes back to
    // "Demo cell payload"
    private let cellSchema = "message#_ text:string = Message;"
    private let cellPreset = "te6cckEBAQEAEwAAIkRlbW8gY2VsbCBwYXlsb2FkLLGnEA=="

    /// The operation waiting for the wallet; every row is disabled meanwhile.
    @State private var running: Action?
    /// The operation started last — what the sheet's Retry repeats, so the
    /// title its outcome is logged under.
    @State private var lastAction: Action?

    var body: some View {
        DemoCard(title: "Actions") {
            VStack(alignment: .leading, spacing: 0) {
                ForEach(Action.allCases) { action in
                    if action != .send { Divider() }
                    row(action)
                }
            }
        }
        // A Retry runs after `run` has already logged the failure it repeats,
        // so its outcome is not returned to anyone: it arrives here. The first
        // attempt is logged by `run`, hence the filter.
        .onReceive(tonConnect.operationResults) { outcome in
            guard outcome.isRetry, let action = lastAction else { return }
            switch outcome.result {
            case .success(let response): record(action, response)
            case .failure(let error): log.add(action.rawValue, Self.outcome(of: error))
            }
        }
    }

    private func description(_ action: Action) -> String {
        switch action {
        case .send: return "\(amountTON) GRAM to your own address"
        case .signText: return "“\(signTextPreset)”"
        case .signBinary: return "“\(signBinaryPreset)”, base64-encoded"
        case .signCell: return "A fixed cell: “Demo cell payload”"
        }
    }

    private func row(_ action: Action) -> some View {
        Button {
            run(action)
        } label: {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(action.rawValue).font(.body).foregroundStyle(.primary)
                    Text(description(action)).font(.subheadline).foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
                if running == action {
                    ProgressView()
                } else {
                    Image(systemName: "chevron.right")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(.tertiary)
                }
            }
            .padding(.vertical, 8)
            .frame(minHeight: 56)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(running != nil)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(action.rawValue), \(description(action))")
        .accessibilityAddTraits(.isButton)
    }

    // MARK: - The operations

    private func run(_ action: Action) {
        running = action
        lastAction = action
        Task {
            defer { running = nil }
            do {
                let response = try await perform(action)
                record(action, response)
            } catch {
                log.add(action.rawValue, Self.outcome(of: error))
            }
        }
    }

    private func perform(_ action: Action) async throws -> WalletResponse {
        let network = tonConnect.account?.network   // from the session, never hard-coded
        switch action {
        case .send:
            // the recipient is your own address, so a live run costs nothing
            guard let recipient = tonConnect.account?.userFriendlyAddress() else {
                throw TonConnectError.internalError(message: "no connected account")
            }
            let amount = nanotonAmount
            // The closure overload, because validUntil expires: a Retry
            // after a connection problem can land minutes later, and a
            // replayed deadline would reach the wallet already stale.
            return try await tonConnect.sendTransaction {
                SendTransactionPayload(
                    validUntil: Int(Date().timeIntervalSince1970) + 300,
                    network: network,
                    from: nil,
                    messages: [SendTransactionPayload.Message(
                        address: recipient,
                        amount: amount,
                        payload: nil,
                        stateInit: nil)]
                )
            }
        case .signText:
            return try await tonConnect.signData(.text(text: signTextPreset, network: network, from: nil))
        case .signBinary:
            // the user never sees base64; the example encodes it
            let encoded = Data(signBinaryPreset.utf8).base64EncodedString()
            return try await tonConnect.signData(.binary(bytes: encoded, network: network, from: nil))
        case .signCell:
            return try await tonConnect.signData(.cell(schema: cellSchema, cell: cellPreset,
                                                       network: network, from: nil))
        }
    }

    /// GRAM to nanotons through Decimal — money never goes through a binary float:
    /// "0.01" → "10000000"
    private var nanotonAmount: String {
        let ton = Decimal(string: amountTON) ?? 0
        var scaled = ton * Decimal(1_000_000_000)
        var rounded = Decimal()
        NSDecimalRound(&rounded, &scaled, 0, .plain)
        return NSDecimalNumber(decimal: rounded).stringValue
    }

    // MARK: - Reading the answer

    /// A wallet's refusal arrives as `WalletResponse.error`, not as a thrown
    /// error; the package's own mapping tells a decline from a failure.
    private func record(_ action: Action, _ response: WalletResponse) {
        switch response {
        case .success(let result, _):
            if action == .send {
                log.add(action.rawValue, .sent, value: result)   // the BOC of the sent message
            } else {
                log.add(action.rawValue, .signed, value: Self.signature(in: result))
            }
        case .error(let code, let message, _):
            if case .walletDeclined = OperationState.failure(fromWalletResponseError: code, message: message) {
                log.add(action.rawValue, .declined)
            } else {
                log.add(action.rawValue, .walletError)
            }
        }
    }

    /// `signData` returns the wallet's JSON object as text
    /// (`{"address","payload","signature","timestamp"}`); the signature is the
    /// part worth showing. Anything else is shown whole.
    private static func signature(in result: String) -> String {
        guard let data = result.data(using: .utf8),
              let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let signature = object["signature"] as? String else { return result }
        return signature
    }

    private static func outcome(of error: Error) -> ResultsLog.Outcome {
        switch error as? TonConnectError {
        case .walletDeclined: return .declined
        case .network, .timeout: return .connectionProblem
        default: return .walletError
        }
    }
}
