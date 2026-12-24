# Demo

A small SwiftUI app that exercises the whole flow against a real wallet:
connect, restore a session across launches, send a transaction, sign text,
binary and a cell, see what the wallet returned, disconnect.

It is a small café. **Menu** is what an app built on the package might look
like: fill an order, pay for it through the wallet with one transfer. **Orders**
shows the receipt. **Profile** is the connected wallet. Debug builds add
**Playground**, the control panel: every operation as a one-tap preset, the
wallet's answers, and the options for the package's UI.

```bash
open Demo.xcodeproj
```

It depends on the package by relative path (`../..`), so it always builds against
the working tree rather than a published version. That is deliberate: the app is
also how CI notices that a change broke the public API — the compiler complains
here before a consumer ever sees a release.

## What is worth reading

- `CompositionRoot.swift` — the whole setup: one `TonConnect(manifestUrl:)`.
  `DemoApp.swift` hands the same instance to the views and to the café's model.
- `ContentView.swift` — the root: the tabs, with `tonConnectOperationSheet`
  attached once above them, so the sheet narrates an operation whichever tab
  started it. `ConnectButton` there is `TonConnectButton` with the Playground's
  picker option; every connect button in the app is that one.
- `CafeModel.swift` — the app's own model consuming the package, the part worth
  copying into an app: it pays with the closure overload of `sendTransaction`,
  reads the wallet's answer, and follows the operation sheet's Retry on
  `operationResults`, whose outcome never returns to the call that failed. A
  receipt means the wallet signed the payment and returned it; a real café
  confirms the payment on-chain, on its backend, before it starts cooking.
  `MenuView.swift`, `OrderView.swift` and `OrdersView.swift` only draw it, with
  the shared pieces in `CafeStyle.swift`.
- `ProfileView.swift` — the connected wallet and an explicit `disconnect()`;
  disconnected, an invitation to connect.
- `ActionsList.swift` — the four operations of the Playground tab: send to
  your own address with the closure overload of `sendTransaction`, and sign
  text, binary and a cell. Every operation is a fixed preset shown read-only,
  so the screen demonstrates the SDK instead of a form validator. Each one
  reads the wallet's answer — the BOC of a sent transaction, the signature of
  signed data, or the error — into the results log.
- `WalletCard.swift` — the connected wallet: its name and icon from the public
  wallets registry, the network, and `TonConnectButton`, which in this state
  shows the address with a menu to copy it or disconnect.
- `Playground.swift` — the wallet picker's option, `WalletPickerPreferences`:
  "Compact picker" (`isCompact`); on iOS 26 and later, "Classic look", which
  `ContentView` applies at the root with `tonConnectLook(_:)`; "Outcome
  animation", on here and off in the package by default, applied the same way
  with `tonConnectOutcomeAnimation(_:)`; in debug builds, the outcome previews
  below. It stays on the Playground tab with or without a wallet.
- `Previews.swift` — a toy engine written against the public `TonConnectEngine`
  protocol. The previews never import a real engine, which doubles as proof that
  the protocol is enough to build against.

## Looking at the operation sheet without a wallet

A simulator has no wallet to connect, so debug builds offer two ways to see the
operation sheet on the toy engine:

- **Playground → Preview an outcome**: Success, Declined, Wallet error or
  Network, with or without a wallet and without relaunching. Each tap
  runs a request on a separate toy `TonConnect` with its own sheet; the app's
  session and the results log are left alone. Network fails once, and the
  sheet's Retry then succeeds.
- **Launch arguments**, for the whole connected app:
  `-previewEngine -previewWallet tonkeeper -previewOutcome success` (or
  `declined`, `walletError`, `network`) starts the app already connected to the
  toy wallet, so every action and every payment answers with that outcome. The
  shared scheme lists them, switched off: tick them in Edit Scheme → Run →
  Arguments.

## Running it on a device

The simulator needs nothing. A phone needs your signing team, and that lives in
a file of your own rather than in the project, so running the demo never
changes a tracked file:

1. Copy `Config/Local.xcconfig.example` to `Config/Local.xcconfig`.
2. In it, uncomment `DEVELOPMENT_TEAM` and put your team id there: the ten
   characters shown as Team ID under Membership details at
   developer.apple.com/account.
3. Open `Demo.xcodeproj`, pick your phone as the destination, run.

Git ignores `Config/Local.xcconfig`. `Config/Demo.xcconfig` includes it last
and optionally, so whatever you set there wins, and without it the project
builds exactly as before (CI builds it unsigned).

If Xcode says the bundle identifier `com.tonconnect.swift.example` is not
available — an identifier belongs to the first team that registers it —
uncomment `PRODUCT_BUNDLE_IDENTIFIER` in the same file and give it a
reverse-DNS name of your own. Leave Signing & Capabilities alone: a team or an
identifier picked there is written into the tracked project.

## Changing the project

`Demo.xcodeproj` is generated by [XcodeGen](https://github.com/yonaskolb/XcodeGen)
from `project.yml`; the checked-in project, its shared `Demo` scheme and
`Demo/Info.plist` are its output. To add a file, add it under `Demo/` and run,
from this folder:

```bash
xcodegen generate
```

Settings, Info.plist keys and the scheme's launch arguments are changed in
`project.yml` (or `Config/Demo.xcconfig`), not in Xcode — the next
`xcodegen generate` would overwrite the edit. On a clean checkout the command
changes nothing.

## Running it against a wallet

The app points at a manifest hosted for this demo:

    https://bbetsey.github.io/tc-m/demo.json

TON Connect requires that file to be reachable over HTTPS — wallets fetch it to
show the user who is asking for a connection. Point `CompositionRoot.manifestUrl`
at your own if you fork this.

The send preset and every order transfer the amount shown **to your own
address**, so a live run on mainnet costs only the network fee; the wallet still
needs the amount on its balance. Connect a
testnet wallet if you would rather it cost nothing at all.

A real app that sells things is also subject to the App Store's rules on
payments: digital goods go through In-App Purchase, not a wallet. Check the
current App Review Guidelines, section 3.1, before you build a shop on this.
