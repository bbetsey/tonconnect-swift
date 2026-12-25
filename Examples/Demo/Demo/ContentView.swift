import SwiftUI
import TonConnectCore
import TonConnectUI

/// The root: a small café — the menu, the orders, the profile — and
/// `tonConnectOperationSheet` attached once, above all the tabs, to narrate
/// every send and sign whichever of them started it. Debug builds have the
/// Playground too.
struct ContentView: View {
    private enum Tab: Hashable { case menu, orders, profile, playground }

    @EnvironmentObject private var tonConnect: TonConnect
    @EnvironmentObject private var cafe: CafeModel
    @AppStorage("classicLook") private var classicLook = false
    @AppStorage("expressiveOutcomes") private var expressiveOutcomes = true
    @StateObject private var results = ResultsLog()
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var tab = Tab.menu
    @State private var showsOrder = false
    /// The last order whose receipt has been brought to the front.
    @State private var shownReceipt: Int?

    /// The newest order once the operation sheet is done with its result, nil
    /// while the sheet still shows one.
    private var receiptToShow: Int? {
        tonConnect.operation == nil ? cafe.orders.first?.number : nil
    }

    var body: some View {
        TabView(selection: $tab) {
            MenuView(showsOrder: $showsOrder)
                .tabItem { Label("Menu", systemImage: "fork.knife") }
                .tag(Tab.menu)
            OrdersView { tab = .menu }
                .tabItem { Label("Orders", systemImage: "bag") }
                .tag(Tab.orders)
            ProfileView()
                .tabItem { Label("Profile", systemImage: "person.crop.circle") }
                .tag(Tab.profile)
            #if DEBUG
            PlaygroundTab(results: results)
                .tabItem { Label("Playground", systemImage: "slider.horizontal.3") }
                .tag(Tab.playground)
            #endif
        }
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.25), value: tonConnect.account == nil)
        // A paid order: on to its receipt, but only after the sheet has played
        // the success to the end.
        .onChange(of: receiptToShow) { number in
            guard let number, number != shownReceipt else { return }
            shownReceipt = number
            tab = .orders
            // The order screen closes unseen, once the tabs have changed.
            Task {
                try? await Task.sleep(nanoseconds: 600_000_000)
                showsOrder = false
            }
        }
        .tonConnectOperationSheet(tonConnect)
        // After the operation sheet, so the sheet's content gets it too.
        .tonConnectLook(classicLook ? .classic : .liquidGlass)
        .tonConnectOutcomeAnimation(expressiveOutcomes ? .expressive : .plain)
        .onChange(of: tonConnect.account == nil) { disconnected in
            if disconnected { results.clear() }
        }
    }
}

/// One capsule for every state: "Connect Wallet", "Connecting…", then the
/// address with a menu to copy it or disconnect. Every connect button in the
/// app is this one, so the Playground's picker option reaches all of them.
struct ConnectButton: View {
    @EnvironmentObject private var tonConnect: TonConnect
    @AppStorage("pickerIsCompact") private var pickerIsCompact = false

    var body: some View {
        TonConnectButton(tonConnect, pickerPreferences: WalletPickerPreferences(isCompact: pickerIsCompact))
    }
}
