import SwiftUI
import TonConnectCore
import TonConnectUI

/// The whole integration in one place: a `TonConnectButton` to connect, the
/// operations once connected, and `tonConnectOperationSheet` at the root to
/// narrate every send and sign.
struct ContentView: View {
    @EnvironmentObject var tonConnect: TonConnect
    @AppStorage("pickerIsCompact") private var pickerIsCompact = false
    @AppStorage("classicLook") private var classicLook = false
    @AppStorage("expressiveOutcomes") private var expressiveOutcomes = true
    @StateObject private var results = ResultsLog()
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        NavigationStack {
            GeometryReader { proxy in
                ScrollView {
                    VStack(spacing: DemoStyle.spacing) {
                        if let account = tonConnect.account {
                            connected(account)
                        } else {
                            // Centred in the upper part of the screen, above the Playground.
                            disconnected.frame(minHeight: max(proxy.size.height * 0.62, 280))
                        }
                        Playground()
                    }
                    .frame(maxWidth: DemoStyle.columnWidth)
                    .padding(DemoStyle.spacing)
                    .frame(maxWidth: .infinity)
                }
            }
            .background(Color(.systemGroupedBackground))
            .navigationTitle("TON Connect Demo")
            .navigationBarTitleDisplayMode(.inline)
            // The hero carries the title until a wallet is connected.
            .toolbar(tonConnect.account == nil ? .hidden : .visible, for: .navigationBar)
        }
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.25), value: tonConnect.account == nil)
        .tonConnectOperationSheet(tonConnect)
        // After the operation sheet, so the sheet's content gets it too.
        .tonConnectLook(classicLook ? .classic : .liquidGlass)
        .tonConnectOutcomeAnimation(expressiveOutcomes ? .expressive : .plain)
        .onChange(of: tonConnect.account == nil) { disconnected in
            if disconnected { results.clear() }
        }
    }

    /// One capsule for every state: "Connect Wallet", "Connecting…", then the
    /// address with a menu to copy it or disconnect.
    private var connectButton: some View {
        TonConnectButton(tonConnect, pickerPreferences: WalletPickerPreferences(isCompact: pickerIsCompact))
    }

    private var disconnected: some View {
        VStack(spacing: 12) {
            Text("TON Connect Demo")
                .font(.largeTitle.bold())
                .multilineTextAlignment(.center)
            Text("Connect a wallet, send a transaction, sign data.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
            connectButton
                .padding(.top, 12)
            Text("Nothing is sent until you confirm it in your wallet.")
                .font(.footnote)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .transition(.opacity.combined(with: .move(edge: .top)))
    }

    private func connected(_ account: Account) -> some View {
        VStack(spacing: DemoStyle.spacing) {
            WalletCard(account: account, walletName: tonConnect.connectedWalletName) { connectButton }
            ActionsList(tonConnect: tonConnect, log: results)
            if !results.entries.isEmpty {
                ResultsLogView(log: results)
            }
        }
        .transition(.opacity.combined(with: .move(edge: .bottom)))
    }
}
