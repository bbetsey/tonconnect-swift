import SwiftUI
import TonConnectCore

/// The last few results, newest first, in memory only: what came back from the
/// wallet after the sheet closed.
@MainActor
final class ResultsLog: ObservableObject {
    enum Outcome {
        case sent, signed, declined, walletError, connectionProblem

        var word: String {
            switch self {
            case .sent: return "Sent"
            case .signed: return "Signed"
            case .declined: return "Declined"
            case .walletError: return "Wallet error"
            case .connectionProblem: return "Connection problem"
            }
        }
    }

    struct Entry: Identifiable {
        let id = UUID()
        let title: String
        let outcome: Outcome
        let date: Date
        /// What the wallet returned for a success: the BOC, or the signature.
        let value: String?
    }

    @Published private(set) var entries: [Entry] = []

    func add(_ title: String, _ outcome: Outcome, value: String? = nil) {
        entries.insert(Entry(title: title, outcome: outcome, date: Date(), value: value), at: 0)
        entries = Array(entries.prefix(5))
    }

    func clear() { entries = [] }
}

struct ResultsLogView: View {
    @ObservedObject var log: ResultsLog
    @StateObject private var copy = CopyFeedback()

    var body: some View {
        DemoCard(title: "Recent results") {
            ForEach(log.entries) { entry in
                if entry.id != log.entries.first?.id { Divider() }
                row(entry)
            }
        }
    }

    private func row(_ entry: ResultsLog.Entry) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: entry.outcome.symbol)
                .font(.title3)
                .foregroundStyle(entry.outcome.color)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(entry.title).font(.body)
                Text("\(entry.date.formatted(.dateTime.hour().minute().second())) · \(entry.outcome.word)")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                if let value = entry.value {
                    Button {
                        copy.copy(value, id: entry.id.uuidString)
                    } label: {
                        Text(copy.copiedID == entry.id.uuidString
                             ? "Copied" : shortened(value, head: 10, tail: 6))
                            .font(.subheadline.monospaced())
                    }
                    .accessibilityHint("Double-tap to copy")
                }
            }
            Spacer(minLength: 0)
        }
    }
}

private extension ResultsLog.Outcome {
    var symbol: String {
        switch self {
        case .sent, .signed: return "checkmark.circle.fill"
        case .declined: return "xmark.circle.fill"
        case .walletError: return "exclamationmark.circle.fill"
        case .connectionProblem: return "wifi.slash"
        }
    }

    var color: Color {
        switch self {
        case .sent, .signed: return .green
        case .declined: return .gray
        case .walletError: return .red
        case .connectionProblem: return .orange
        }
    }
}
