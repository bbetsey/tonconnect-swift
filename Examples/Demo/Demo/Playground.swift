import SwiftUI
import TonConnectCore
import TonConnectUI

/// Options for the package's UI, and — in debug builds — the operation sheet's
/// outcomes on demand, without a wallet.
struct Playground: View {
    // The picker's option, the look and the outcome animation, remembered
    // across launches.
    @AppStorage("pickerIsCompact") private var pickerIsCompact = false
    @AppStorage("classicLook") private var classicLook = false
    @AppStorage("expressiveOutcomes") private var expressiveOutcomes = true

    var body: some View {
        DemoCard(title: "Playground") {
            Toggle("Compact picker", isOn: $pickerIsCompact)
            // Below iOS 26 the look is always classic.
            if #available(iOS 26.0, *) {
                Toggle("Classic look", isOn: $classicLook)
            }
            Toggle("Outcome animation", isOn: $expressiveOutcomes)
            #if DEBUG
            Divider()
            OutcomePreviews()
            #endif
        }
    }
}

#if DEBUG
/// The real operation sheet on the toy engine (`Previews.swift`): a second
/// `TonConnect`, made for each tap, with its own sheet. It never touches the
/// app's session, and nothing here reaches the results log.
private struct OutcomePreviews: View {
    @State private var preview: TonConnect?

    private let outcomes: [(String, PreviewEngine.Outcome)] = [
        ("Success", .success), ("Declined", .declined),
        ("Wallet error", .walletError), ("Network", .network)
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Preview an outcome")
            Text("The operation sheet on a toy wallet; nothing is sent.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 130), spacing: 8)], spacing: 8) {
                ForEach(outcomes, id: \.0) { title, outcome in
                    Button { show(outcome) } label: {
                        Text(title).frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)
                }
            }
        }
        .background {
            if let preview { Color.clear.tonConnectOperationSheet(preview) }
        }
    }

    private func show(_ outcome: PreviewEngine.Outcome) {
        let tonConnect = CompositionRoot.makeOutcomePreviewTonConnect(outcome: outcome)
        preview = tonConnect
        Task {
            // The toy wallet connects through its event stream; give it a turn,
            // so the sheet shows its icon.
            try? await Task.sleep(nanoseconds: 100_000_000)
            _ = try? await tonConnect.signData(.text(text: "Outcome preview", network: nil, from: nil))
        }
    }
}
#endif
