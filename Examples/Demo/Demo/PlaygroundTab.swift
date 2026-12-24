import SwiftUI
import TonConnectCore

/// The control panel: every operation as a fixed preset, what the wallet
/// returned, and the options for the package's UI. The options stay reachable
/// without a wallet.
struct PlaygroundTab: View {
    @EnvironmentObject private var tonConnect: TonConnect
    @ObservedObject var results: ResultsLog

    var body: some View {
        DemoScreen(title: "Playground") {
            if tonConnect.account != nil {
                ActionsList(tonConnect: tonConnect, log: results)
                    .transition(.opacity)
                if !results.entries.isEmpty {
                    ResultsLogView(log: results)
                }
            } else {
                DemoCard {
                    Text("Connect a wallet, send a transaction, sign data.")
                        .font(.headline)
                    ConnectButton()
                        .frame(maxWidth: .infinity)
                        .padding(.top, 4)
                    Text("Nothing is sent until you confirm it in your wallet.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
                .transition(.opacity)
            }
            Playground()
        }
    }
}
