import Testing
import TonConnectCore
import TonConnectUI

/// The 1.0.1 initializers stay separate declarations: they can be taken as
/// function values, and a one-argument call still resolves.
@MainActor
struct InitializerCompatibilityTests {

    @Test func testOneArgumentInitializersAreUsableAsFunctionValues() {
        let makeButton: (TonConnect) -> TonConnectButton = TonConnectButton.init
        let makePicker: (TonConnect) -> WalletPickerSheet = WalletPickerSheet.init(tonConnect:)
        let callButton: (TonConnect) -> TonConnectButton = { TonConnectButton($0) }
        let callPicker: (TonConnect) -> WalletPickerSheet = { WalletPickerSheet(tonConnect: $0) }
        _ = (makeButton, makePicker, callButton, callPicker)
    }
}
