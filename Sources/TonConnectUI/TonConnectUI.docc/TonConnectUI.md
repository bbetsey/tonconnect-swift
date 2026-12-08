# ``TonConnectUI``

The connect flow as SwiftUI views: a button, a wallet picker, and one sheet that
narrates every operation.

## Overview

Adding ``TonConnectButton`` to a screen is the whole connect flow — the picker,
the QR for connecting from a second device, the connected state with a disconnect
menu. Attaching `tonConnectOperationSheet(_:)` to the app's root gives every
send and sign a window that follows it from "waiting for you" to an outcome.
``WalletPickerPreferences`` adjusts the picker's home screen, through the button
or ``WalletPickerSheet`` presented on its own.

The facade is passed explicitly rather than read from the environment: a
forgotten dependency should be a compile error, not a crash in front of a user.

## Topics

### Views

- ``TonConnectButton``
- ``WalletPickerSheet``
- ``WalletPickerPreferences``

### The look

On iOS and macOS 26 and later the views draw the system's Liquid Glass, on
earlier systems the classic look of `@tonconnect/ui`. `tonConnectLook(_:)` on
the app's root asks for the classic look on every system. It goes after
`tonConnectOperationSheet(_:)`; applied before it, it does not reach the
operation sheet.

- ``TonConnectLook``

### The operation sheet's outcomes

The operation sheet shows an outcome as `@tonconnect/ui` does: the badge and
the title change in place. `tonConnectOutcomeAnimation(_:)` with `.expressive`
turns on the package's own animation instead. It goes on the app's root, after
`tonConnectOperationSheet(_:)`.

- ``TonConnectOutcomeAnimation``

### The wallet registry

The wallets the picker offers: the registry's disk cache or the snapshot bundled
with the package at once, refreshed from the network in the background, and laid
out in the order the registry's ranks ask for.

- ``WalletsListEntry``
- ``WalletsListLoader``

### Connecting from a second device

For an app that draws its own QR instead of using the picker: the bridges of
every wallet in the registry, or of the wallets you choose, and the link arrives
in `TonConnect.connectLink`.

- ``TonConnectCore/TonConnect/connectWithQR(items:timeout:)``
- ``TonConnectCore/TonConnect/connectWithQR(wallets:items:timeout:)``
