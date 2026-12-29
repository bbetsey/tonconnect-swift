![Native TON Connect SDK for Swift](.github/banner.jpg)

# TonConnect for Swift

A native Swift implementation of [TON Connect](https://docs.ton.org/develop/dapps/ton-connect/overview)
for the dApp side, with a SwiftUI interface included.

No web view, no JavaScript runtime on the critical path: the protocol — session
crypto, the SSE bridge, the RPC envelope — is implemented in Swift, and the
wallet picker, the connect button and the operation sheet are plain SwiftUI views.

> **Status: 1.0.** The package works end to end and is exercised against live
> wallets on a real device. The public API is stable: a release that breaks it
> is 2.0.0, so the version requirement below is safe to take as written.

> **Unofficial.** This is an independent implementation, not affiliated with or
> endorsed by the TON Foundation or tonkeeper. It implements the dApp side of the
> protocol; the official iOS package, [ton-connect/kit-ios](https://github.com/ton-connect/kit-ios),
> is for the wallet side. "TON Connect" is used here to name the protocol this
> package speaks.

## What you can build

A wallet can do two things for an app, and the package gives you both. A
connection carries the user's address, so an app can recognise a returning
customer without inventing an account system. A transaction request asks the
wallet to move funds — to your address for a purchase, to a contract for a mint,
to wherever the user approves. Signing data covers the rest: proving ownership of
an address to your backend without a password.

What the package does not do is watch the chain. `sendTransaction` returns when
the wallet reports that it signed and broadcast the message; whether the transfer
settled is a question for a node or an indexer. Any flow where the user receives
something in exchange for payment needs that check on a server you control. This
is the half that talks to the wallet, and deliberately only that half.

## Requirements

- iOS 16+
- Swift 5.10+
- A TON Connect manifest hosted over HTTPS

## Installation

Add the package with Swift Package Manager:

```swift
dependencies: [
    .package(url: "https://github.com/bbetsey/tonconnect-swift.git", from: "1.0.0")
]
```

Then depend on the products you need:

```swift
.target(name: "MyApp", dependencies: [
    .product(name: "TonConnectSDK", package: "tonconnect-swift"),  // the facade + the default engine
    .product(name: "TonConnectUI",  package: "tonconnect-swift"),  // the SwiftUI views (optional)
])
```

## Quick start

**1. Host a manifest.** TON Connect requires a small JSON file at a public HTTPS
URL — wallets fetch it to show the user who is asking for a connection:

```json
{
  "url": "https://example.com",
  "name": "My App",
  "iconUrl": "https://example.com/icon-180.png"
}
```

**2. Create the facade once, at the composition root.** It restores a previous
session by itself on creation:

```swift
import TonConnectCore
import TonConnectSDK

let tonConnect = try TonConnect(manifestUrl: "https://example.com/tonconnect-manifest.json")
```

The session is stored in the Keychain by default; pass your own
`any TonConnectStorage` to change that.

**3. Drop in the UI.** The button carries the whole connect flow — the wallet
picker, the QR for connecting from a second device, the connected state with a
disconnect menu. The sheet modifier shows every send/sign operation:

```swift
import SwiftUI
import TonConnectCore
import TonConnectUI

struct ContentView: View {
    @EnvironmentObject var tonConnect: TonConnect

    var body: some View {
        VStack {
            if let account = tonConnect.account {
                Text(account.address)
            }
            TonConnectButton(tonConnect)
        }
        .tonConnectOperationSheet(tonConnect)
    }
}
```

The picker's home screen leads with "Connect Telegram" and a row of wallets in
the registry's order. One option, off by default, folds the wallets row away
under an "Other wallets" button:

```swift
TonConnectButton(tonConnect,
                 pickerPreferences: WalletPickerPreferences(isCompact: true))
```

`WalletPickerSheet(tonConnect:preferences:)` takes the same option when you
present the picker yourself.

On iOS 26 and later the button, the picker and the operation sheet draw the
system's Liquid Glass. To keep the classic look of `@tonconnect/ui` there as
well, set it on the app's root, after `tonConnectOperationSheet(_:)` — applied
before it, it does not reach the operation sheet:

```swift
ContentView()
    .tonConnectOperationSheet(tonConnect)
    .tonConnectLook(.classic)
```

The operation sheet shows an outcome the way `@tonconnect/ui` does: the badge
and the title change in place. The package also has an animation of its own —
the pending texts are drawn into the wallet's icon, and a success sends a green
wave across the sheet. It is off unless you ask for it, in the same place:

```swift
ContentView()
    .tonConnectOperationSheet(tonConnect)
    .tonConnectOutcomeAnimation(.expressive)
```

`TonConnect` is an `ObservableObject`: `state`, `account`, `operation` and
`connectLink` drive your own views just as well. For a QR of your own,
`connectWithQR(items:)` from `TonConnectUI` subscribes to the bridge of every
wallet in the registry and publishes the link to render in `connectLink`;
`connectWithQR(wallets:items:)` does the same for the wallets you choose.

![Picking a wallet, scanning the QR to connect from another device, waiting for the wallet to confirm, and the transaction sent](.github/flow.jpg)

Those four screens are the calls above doing their work, the last one with
`.expressive` — no other UI code. The café behind them is the demo app in
[Examples/Demo](Examples/Demo).

## Sending a transaction

```swift
_ = try await tonConnect.sendTransaction {
    SendTransactionPayload(
        validUntil: Int(Date().timeIntervalSince1970) + 300,
        network: account.network,
        from: nil,
        messages: [SendTransactionPayload.Message(
            address: "UQ…",
            amount: "10000000",      // nanotons
            payload: nil,
            stateInit: nil)]
    )
}
```

The closure runs again if the user retries after a connection problem, so
`validUntil` is recomputed rather than replayed. Passing a payload by value works
too, and then a retry resends it verbatim — expiry included.

A retry runs after your call has already thrown, so its answer — the BOC, or the
signature — arrives on `operationResults` instead, marked `isRetry`:

```swift
.onReceive(tonConnect.operationResults) { outcome in
    guard outcome.isRetry, case .success(let response) = outcome.result else { return }
    show(response)
}
```

A retry is a new request, not a second look at the first one. A lost connection
or a timeout does not tell whether the wallet already has the first request, and
a wallet that has it can still sign it. Someone who approves both pays twice.
The package cannot recall a request it has sent, so before you offer to pay
again, or hand over goods, look for the first payment on-chain from your server.

By default the call waits for the wallet for as long as it takes; cancelling the
Task is the only way out. An optional `timeout:` puts a deadline on the whole
round trip — including the minutes a person may spend reading the request in the
wallet — after which the request is cancelled and `TonConnectError.timeout` is
thrown:

```swift
_ = try await tonConnect.sendTransaction(timeout: .seconds(180)) { … }
```

## Signing data

```swift
_ = try await tonConnect.signData(.text(text: "Hello",
                                        network: tonConnect.account?.network,
                                        from: nil))
```

`.binary(bytes:…)` and `.cell(schema:cell:…)` are available too.

A wallet's refusal is not an error you have to catch: `sendTransaction` and
`signData` return a typed `WalletResponse`, and the operation sheet renders the
outcome — succeeded, declined by the user, refused by the wallet, or a
connection problem with a retry.

## The example app

[`Examples/Demo`](Examples/Demo) is a small SwiftUI app that runs the whole flow
against a real wallet — connect, restore, send, sign, disconnect. It builds
against the package in this repository rather than a published version, so CI
uses it as an integration test of the public API.

## What is inside

| Product | What it is |
|---|---|
| `TonConnectCore` | The protocol types, the `TonConnect` facade, storage, the engine protocol. No UI, no engine. |
| `TonConnectSDK` | Convenience: `TonConnect(manifestUrl:)` builds the default engine for you. |
| `TonConnectNativeEngine` | The default engine — session crypto, bridge, RPC, all in Swift. |
| `TonConnectUI` | SwiftUI: the connect button, the wallet picker with QR, the operation sheet. |
| `TonConnectTransport` | The SSE client and the HTTP POST helper the engine runs on. |
| `TonConnectJSCoreEngine` | A second engine driving the official JavaScript SDK in JavaScriptCore. Kept for differential testing (see below). |
| `TonConnectConformance` | An engine test suite any implementation can be run against, plus a fake engine for consumers' tests. |

## Two engines, one test suite

The package carries two independent implementations of the same
`TonConnectEngine` protocol, and both are run against the same conformance
suite. The JavaScriptCore engine wraps the official `@tonconnect/sdk`; the
native engine is the product. Agreeing with an independent implementation of the
protocol is a stronger statement than agreeing with our own expectations, which
is why the JS engine stays in the repository even though it is no longer the
default.

Run everything with:

```bash
swift test
```

## Wallets

The flows — connect, restore, send, sign and disconnect — have been exercised on
a physical device against live wallets, not only against a fake bridge.
Wallets disagree with the specification in small ways
(the type of a field, a non-spec error code, how a Telegram Mini App link carries
its parameters), so the package is deliberately tolerant on the wire: an
unexpected shape is accommodated rather than allowed to break a session.

## Contributing

See [CONTRIBUTING.md](CONTRIBUTING.md).

Found something that could cost a user money? Do not open an issue — see
[SECURITY.md](SECURITY.md) and report it privately.

## License

Apache License 2.0 — see [LICENSE](LICENSE).

This package redistributes third-party software, including a bundled build of
the official TON Connect JavaScript SDK and the TweetNaCl C reference
implementation. See [NOTICE](NOTICE) and
[THIRD-PARTY-LICENSES.txt](THIRD-PARTY-LICENSES.txt).
