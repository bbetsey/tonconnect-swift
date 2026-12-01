import SwiftUI
import TonConnectCore
import TonConnectUI

/// What is connected: the wallet, its network, and the connect button, which
/// in this state shows the shortened address with a menu to copy it or
/// disconnect — so the card does not repeat the address.
struct WalletCard<ConnectButton: View>: View {
    let account: Account
    let walletName: String?
    @ViewBuilder var connectButton: () -> ConnectButton

    // The registry is public: matching the name the wallet reported against it
    // gives the wallet's icon and its display name.
    @StateObject private var registry = WalletsListLoader()

    private var entry: WalletsListEntry? {
        walletName.flatMap { WalletsListEntry.matching(walletName: $0, in: registry.wallets) }
    }

    private var name: String { entry?.displayName ?? walletName ?? "Wallet" }

    var body: some View {
        DemoCard {
            HStack(spacing: 12) {
                icon
                VStack(alignment: .leading, spacing: 4) {
                    Text(name).font(.headline)
                    NetworkBadge(network: account.network)
                }
                Spacer(minLength: 0)
            }
            .accessibilityElement(children: .combine)
            connectButton()
                .frame(maxWidth: .infinity)
        }
        .onAppear { registry.load() }
    }

    @ViewBuilder
    private var icon: some View {
        if let image = entry?.image {
            AsyncImage(url: image) { $0.resizable().scaledToFit() } placeholder: { placeholder }
                .frame(width: 44, height: 44)
                .clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
                .accessibilityHidden(true)
        } else {
            placeholder
        }
    }

    private var placeholder: some View {
        Circle()
            .fill(Color(.tertiarySystemFill))
            .frame(width: 44, height: 44)
            .overlay(Text(String(name.prefix(1)).uppercased()).font(.headline))
            .accessibilityHidden(true)
    }
}

/// The network badge is informational only — there is no network switch, and the
/// value comes from the connected account.
struct NetworkBadge: View {
    let network: String

    var body: some View {
        Text(label)
            .font(.footnote.weight(.semibold))
            .foregroundStyle(color)
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(color.opacity(0.15), in: Capsule())
    }

    private var label: String {
        switch network {
        case "-3":   return "TESTNET"
        case "-239": return "MAINNET"
        default:     return "NETWORK"
        }
    }

    private var color: Color {
        switch network {
        case "-3":   return Color(.systemOrange)
        case "-239": return Color(.systemGreen)
        default:     return Color(.systemGray)
        }
    }
}
