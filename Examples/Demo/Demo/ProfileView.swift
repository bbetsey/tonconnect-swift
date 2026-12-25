import SwiftUI
import TonConnectCore

/// The connected wallet, and a way out.
struct ProfileView: View {
    @EnvironmentObject private var tonConnect: TonConnect

    var body: some View {
        DemoScreen(title: "Profile") {
            if let account = tonConnect.account {
                WalletCard(account: account, walletName: tonConnect.connectedWalletName) { ConnectButton() }
                Button(role: .destructive) {
                    // The facade resets to disconnected even when the wallet
                    // cannot be told, so the error is not worth showing.
                    Task { try? await tonConnect.disconnect() }
                } label: {
                    Text("Disconnect").frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
                .tint(.red)
                .controlSize(.large)
            } else {
                DemoCard {
                    Text("No wallet connected")
                        .font(.headline)
                    Text("Connect one to pay for your order.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                    ConnectButton()
                        .frame(maxWidth: .infinity)
                        .padding(.top, 4)
                }
            }
        }
    }
}
