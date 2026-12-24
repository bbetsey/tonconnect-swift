import SwiftUI
import TonConnectCore

@main
struct DemoApp: App {
    @StateObject private var tonConnect: TonConnect
    @StateObject private var cafe: CafeModel

    init() {
        let tonConnect = CompositionRoot.makeTonConnect()
        _tonConnect = StateObject(wrappedValue: tonConnect)
        // The app's own model gets the same facade the views use.
        _cafe = StateObject(wrappedValue: CafeModel(tonConnect: tonConnect))
    }

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(tonConnect)
                .environmentObject(cafe)
        }
    }
}
