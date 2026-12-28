# Changelog

The format follows [Keep a Changelog](https://keepachangelog.com/en/1.1.0/), and
this package follows [Semantic Versioning](https://semver.org/spec/v2.0.0.html).
From 1.0.0 on, a release that breaks the public API moves the major number, and
nothing else does. Before that, while the major was zero, the package already
held itself to the same rule rather than to the weaker one Semantic Versioning
allows a zero-major package. That is what makes the `from:` requirement in the
installation snippet safe to follow — every version it accepts is meant to keep
compiling.

## Unreleased

A minor release: the wallet picker now follows upstream's `@tonconnect/ui`
6.0.0 modal, and the wallet registry is read from the address upstream's
`@tonconnect/sdk` 5.1.0 reads it from. The public API only grows — new fields
and helpers on `WalletsListEntry`, picker options whose defaults keep the
standard home screen, and a stream of operation outcomes on `TonConnect` — so
every existing call compiles as before. The picker is
what changes for an app that already ships it: the "Connect Telegram" button
now connects a different wallet, described below. The vendored JavaScript SDK
behind `TonConnectJSCoreEngine` moves from `@tonconnect/sdk` 4.0.0 to 5.1.0.

### Added

- `TonConnect.operationResults`, a publisher of `OperationResult`: the outcome
  of every send and sign attempt that finishes, as the call returned or threw
  it, with `isRetry` set for the repeats `retryLastOperation()` starts. A
  retry's answer, the BOC or the signature, used to reach the app nowhere,
  because the call it repeats had already thrown. Values arrive on the main
  actor after `operation` shows the outcome; nothing is buffered for a late
  subscriber.
- `WalletPickerPreferences`, passed to `WalletPickerSheet(tonConnect:preferences:)`
  or to `TonConnectButton(_:pickerPreferences:)` for the picker the button
  opens — upstream's `uiPreferences.isCompact`. `isCompact` folds the wallets
  row away under an "Other wallets" button that shows the row's first icons;
  the row starts folded each time the picker appears. Off by default.
- `WalletsListEntry.rank`, the 1-based place the registry asks for a wallet,
  and `WalletsListEntry.orderedByRank(_:)`, which applies it as upstream does:
  a wallet whose place is taken gets the next free one, and wallets without a
  rank fill the remaining places in their incoming order.
  `WalletsListEntry.shufflingRankTies(_:)` puts wallets that share a rank in a
  random order among their places; `shufflingRankTies(_:using:)` takes a
  generator, for a repeatable result. Only a positive integer is kept as a
  rank; any other value decodes as `nil` and the entry stays in the list.
- `WalletsListEntry.displayName`: the name without a trailing note in
  parentheses, so "Walt (ex. Wallet)" becomes "Walt". The picker shows it on
  tiles, buttons, titles and captions.
- The QR screens have Open Link and Copy Link buttons under the code. Copy Link
  copies the link the QR encodes and reads "Copied" for a moment after a tap;
  Open Link opens that link with the return strategy added.
- `TonConnectLook` and the `tonConnectLook(_:)` view modifier. `.liquidGlass`,
  the default, keeps Liquid Glass on iOS and macOS 26 and later and the
  classic look below; `.classic` gives the button, the picker and the
  operation sheet the classic look on every system version. The views read it
  from the environment, so it goes on the app's root, after
  `tonConnectOperationSheet(_:)`.
- `TonConnectOutcomeAnimation` and the `tonConnectOutcomeAnimation(_:)` view
  modifier, set in the same place. `.plain`, the default, shows an outcome on
  the operation sheet as `@tonconnect/ui` does: the badge and the title change
  in place with a short fade. `.expressive` turns on the package's own
  animation of the outcomes, described under Changed.

### Changed

- "Connect Telegram" now connects the registry's `telegram` entry, Telegram's
  own wallet (`https://t.me/sendgrams`), as upstream does. It used to connect
  `telegram-wallet`, which the registry now names "Walt (ex. Wallet)"; that
  wallet is an ordinary tile in the row now. The button is a capsule with
  Telegram's paper-plane glyph, and the home screen has the Telegram diamond
  above its title when the button is shown.
- The wallets row shows every wallet when there are at most seven besides the
  promoted ones; with more, it shows the first three and a "View all wallets"
  tile whose collage previews the next four. The collage used to skip the
  fourth wallet.
- The row and the All Wallets grid follow the registry's `rank`, with ties
  shuffled when the picker appears and when a fresh list arrives, never on a
  redraw, so tiles do not jump under a finger.
- The picker's strings follow upstream's 6.0.0 English locale. The home title
  is "Use your Telegram wallet" when the Telegram button is shown, otherwise
  "Connect your TON wallet"; the home subtitle is gone; the row is introduced
  by "Or choose another app:" ("Choose an app:" without a button above it);
  the per-wallet QR caption is "Scan the QR code with your phone’s or
  <wallet>’s camera"; the wallet's download button reads "Get" instead of "GET".
  One deliberate difference from upstream: "Connection declined" appears only
  when the wallet refused, and any other failure still reads "Connection
  failed".
- The screen that waits for the wallet shows the wallet's icon in a ring
  instead of a spinner. While it waits, a lit quarter of the ring runs round
  it, one lap in 1.4 seconds; the ring is round for Telegram's round icon and
  a rounded square for the others. When the attempt fails, the ring stops,
  takes the error colour, and a badge marks the icon.
- The picker moves as upstream's modal does. Screens change by a crossfade,
  and the sheet slides to its new height instead of jumping to it. A light
  band crosses "Connect Telegram" twice shortly after the home screen appears,
  then stops; Gram Wallet's tile has a soft blue glow under its icon and a
  shine of its own.
  In All Wallets the Gram Wallet and Telegram icons shine, and Gram Wallet
  goes without its glow beside Telegram. Buttons and tiles shrink a little
  while pressed. In compact mode the wallets row fades in under "Other
  wallets" as the sheet grows, the toggle's icons fold away and its chevron
  turns over. With Reduce Motion on, the shines and the row's motion are off,
  the ring's lap takes 4 seconds, and the crossfade and the press feedback
  stay.
- The picker's controls are drawn as upstream draws them. The round buttons in
  the header are 44pt circles: Liquid Glass on iOS 26 and later (unless the
  app asks for the classic look), a light chip with a soft shadow below. The
  close button of the operation sheet is the
  same 44pt circle, where it was 32pt, and below iOS 26 the same light chip
  as the picker's, where it was a grey disc. The glyphs on those circles (close,
  back and the home screen's QR) are upstream's icons, drawn at 22pt, where
  they were SF Symbols; so are the QR glyph on "Show QR Code" and the arrow
  on Retry. "Connect Telegram" is drawn as upstream's Telegram button on
  every iOS version: Telegram's blue, a light wash fading down from the top,
  a bright top rim, a faint light outline and a soft glow of its own blue
  below. It was the app's accent colour, as Liquid Glass on iOS 26 and later.
- Below iOS 26, where there is no Liquid Glass, the picker and the operation
  sheet take the colours of `@tonconnect/ui`: solid sheets in #1D2633 in the
  dark theme and white in the light one, its blue-grey secondary text, and a
  light chip for the "View all wallets" tile, where they were the system's
  sheets and greys. On iOS 26 and later they stay the system's Liquid Glass
  sheets, unless the app asks for the classic look.
- While an operation waits for the wallet, the sheet shows the connected
  wallet's icon in the ring with the running segment, as upstream's does,
  where it showed a spinner; the spinner remains for a wallet the list does
  not know. "Open wallet", Retry, Show QR Code and "Get" are blue pills
  sized as upstream's buttons: "Open wallet", Retry and Show QR Code have a
  light top edge, "Get" has none, and after a failed attempt Retry is
  filled with the blue; Open Link, Copy Link and "Other wallets" are neutral
  pills. The wallet's name and "Get" sit in a card of
  their own above the sheet's bottom edge, and "Get" is a button, where it
  was a text link on a grey bar across the sheet.
- On iOS the Telegram diamond, on the home screen and in the universal QR, is
  upstream's 3D model, drawn with Metal, where it was a still picture: it
  turns on its own, gets a spin each time it appears, swells while pressed,
  turns three times when tapped and can be dragged round and tilted, then
  tips back level. The still picture stays where the model does not run: with
  Reduce Motion, until the model's first frame (it then fades out in 0.2s),
  on a device that draws it at under 20 frames a second, and on macOS. The
  model draws only while its sheet is on screen and the app is in the
  foreground. Its data adds about 540 KB to the package's resources.
- On iOS the wallet opens directly where it can, without a stop in Safari.
  `SystemWalletOpener` first offers an https link as a universal link only;
  for a `t.me` link that the system does not take that way, it then tries
  Telegram's `tg://` form (`tg://resolve?domain=…`, or `tg://sendgrams` for the
  `telegram` entry); only when both report that nothing opened does it open
  the link plainly, as before. No `canOpenURL` is involved, so the app declares
  nothing in its Info.plist. The operation sheet's jump into the wallet and its
  "Open wallet" button, and the QR screens' Open Link, now open through
  `SystemWalletOpener` too, instead of SwiftUI's `openURL` environment action.
  An opener you pass to an engine yourself is used as before.
- The universal QR carries the Telegram diamond in its middle instead of the
  TON glyph.
- The QR codes are drawn as upstream draws them: neighbouring modules merge
  into shapes with rounded outer corners and filleted inner ones, the corner
  markers are rounded rings, and the modules under the logo are left out, so
  the shapes round off around a blank in the middle instead of meeting a
  white square laid over them. The code uses error-correction level M where
  1.0 used H, so the modules are larger than in 1.0 at the same card size.
  Upstream uses L; M is used because for some links the blank under the logo
  takes more than L repairs.
- The sheet's compact height follows the content on the home screen and on
  the wallet and QR screens, instead of the fixed half-screen `.medium`
  detent. A wallet opened from All Wallets takes its own height too: the sheet
  slides down from full height to it, and back up on Back. The wallet screen
  is laid out with upstream's spacing: its icon, text and buttons sit under
  the title instead of floating in the middle of a sheet as tall as the home
  screen.
- The wallet registry is fetched from `https://config.ton.org/wallets-v2.json`
  instead of the `ton-blockchain/wallets-list` repository on GitHub; the
  registry's icons are served from `config.ton.org` too. The bundled snapshot
  is that file as of 2026-11-28: 38 entries, 32 of which apply on iOS (an `ios`
  platform and an SSE bridge) on 25 distinct bridges — up from 36 entries and
  30 on iOS. New: `telegram`, `sociawallet`, and the chrome-only `giftpass`
  and `guarda`; gone: `nicegramWallet` and the chrome-only `tonwallet`. The list
  cached on disk moves to a new file and the one 1.0.1 wrote is removed, so an
  old cache cannot hide the newer snapshot while the network is unreachable.
  `telegram-wallet` is renamed "Walt (ex. Wallet)" and its link moved from
  `t.me/wallet` to `t.me/walt`; Tonkeeper is renamed "Keeper"; Bron now
  declares iOS and Android, Gram Wallet adds chrome, and DeWallet moved its
  bridge.
- `TonConnectJSCoreEngine` runs `@tonconnect/sdk` 5.1.0 instead of 4.0.0, with
  upstream's bridge fixes from 5.0.1 and 5.0.2. Errors land in the same
  `TonConnectError` and `WalletResponse` cases as before, but their message now
  starts with the SDK's error class, `UserRejectsError: [TON_CONNECT_SDK_ERROR]
  UserRejectsError: …` where 4.0.0 printed `Error: [TON_CONNECT_SDK_ERROR]
  _UserRejectsError: …`, and a wallet's code 400 reads `MethodNotSupportedError`
  instead of `UnknownError`. The SDK asks for the wallets list as soon as
  `connect` starts instead of on the first request after it; `connect` does not
  wait for the answer, and a request or restore still waits for it, as before.
- A successful operation no longer swaps the pending screen for a separate
  result with confetti: the badge fades in at its place and the title
  changes. With `tonConnectOutcomeAnimation(.expressive)` the wallet's icon
  on the operation sheet becomes the result itself: the pending texts are sucked into the icon, their ends
  ahead of their middle so that they bend round it as they go, and turn
  round it with the icon (a Metal shader on iOS 17 and later; before that
  they are bent in strips and do not turn), "Open wallet" fades where it
  stands, a multitude of small dots gathers into a halo round it, and
  the icon moves to the middle of the sheet, winding down on the way: it
  makes one turn clockwise while it shrinks to a small disc, its waiting ring
  fades, its shape rounds off into a circle, and the picture turns green. As
  it arrives the disc bursts out past its size and settles, a white checkmark
  is drawn on it, the dots are thrown outward across the sheet, and a green
  wave leaves the badge and runs into
  the sheet's edges instead of passing through them: it flattens against each
  edge in turn, the nearest first, and dies there: nothing comes back off the
  edge. The edge flashes where it is hit and a faint glow runs along it from
  that point towards the corners. The glow is what is left of the wave: it
  reaches deep into the sheet, unevenly, like liquid thrown at the walls,
  deepest along the bottom, higher up one side than the other, with a wavy
  inner edge that sinks back as it fades, and its green is not one colour: a
  light yellow-green on the edge itself, a deeper green inwards, drifting
  slowly along the outline. It fades slowly, and some of it is still on the
  sheet when the sheet dismisses itself, and so are the last of the dots.
  The title comes out from under the badge after the wave, and the haptic
  fires as the wave leaves. The dots are white on a dark sheet and deep
  green on a light one. A wallet the list does not know
  has its spinner turn into the badge the same way. With Reduce Motion on
  the sheet stays plain whatever the app asked for: nothing travels, nothing
  is squeezed and there are no dots and no wave.
- The operation sheet's other outcomes follow the same scheme instead of
  replacing the pending screen with a separate one: the badge is replaced in
  place and the text changes. With `tonConnectOutcomeAnimation(.expressive)`
  the pending texts are
  drawn into the wallet's icon, the dots gather, and the icon rounds off into
  a circle of the outcome's colour with its own glyph. What follows differs,
  and the wave is kept for a success. Declined in the wallet: a grey circle
  with a cross, the ring opens and dissolves, and the dots fall and fade
  (it used to be an orange raised hand). A wallet error: a red circle with an
  exclamation mark, a short red pulse that dies about a third of the sheet
  away, and one damped sideways shake of the badge with the error haptic. A
  lost connection: an orange circle with a no-connection glyph in a ring
  broken into dashes (it used to be red); "Retry" plays the change backwards
  into the pending screen rather than opening a new one. Every title, message,
  button and haptic is as before. With Reduce Motion on the sheet stays
  plain, with no dots, pulse or shake.

### Removed

- The "What is a wallet" screen, the "?" button that opened it, and the
  "TON Connect" footer under the home screen, the All Wallets grid and the
  universal QR. The wallet and per-wallet QR screens keep their footer with the
  wallet's name and "Get".

### Fixed

- The wallet picker is usable in landscape on an iPhone. The sheet fills the
  short screen there, so its screens scroll under a header that stays put,
  its round buttons and title included: the QR screens' Open Link and
  Copy Link, and the bottom of the home screen, were out of reach. Its content
  keeps clear of the sensor housing and the screen's rounded corners at the
  sides, and of the home indicator at the bottom, and it is a centred column
  no wider than 440pt, as upstream's sheet is, with the header's round buttons
  at the sheet's corners; All Wallets keeps its four columns. Turning the phone
  while the picker is open leaves it at the right height for the new
  orientation. The operation sheet's texts and buttons keep to the same 440pt
  column, while its success wave still spans the whole sheet. Portrait is
  unchanged: no iPhone is wider than 440pt there.
- `TonConnectNativeEngine` could still hand a wallet reply without an `id` to
  the one request in flight after a cancelled request, the case 1.0.1 closed:
  the next `sendTransaction` or `signData` returned the answer meant for the
  cancelled one. The engine forgot the cancelled id when the cancelled
  request's POST to the bridge completed after the cancel, or when the cancel
  ran twice. Now a cancelled id is forgotten only when the wallet answers it
  or the session ends. A request whose POST fails or is refused by the bridge
  is remembered the same way, since a failed delivery does not prove that the
  bridge never received the message. Until then, a reply without an `id`
  resolves nothing.
- Retry on the picker's wallet screen while the first attempt was still
  waiting showed "Connection failed" next to a live attempt and hid
  Show QR Code. A new `connect` or `connectWithQR` call ends the pending one
  with `CancellationError`. That attempt used to reset `state` to
  `.disconnected` and clear `connectLink`, and the reset now belongs to the
  latest attempt only. `state` stays `.connecting` with the new attempt's
  link. The picker cancels its previous attempt on Retry and when it opens
  the universal QR, and a cancelled attempt no longer shows a failure.
- A request sent within 1.8 seconds of a success could lose the operation
  sheet: the sheet's delayed dismissal of the success cleared the new
  operation, so the sheet closed and the wallet did not open while the request
  went on waiting. The dismissal now clears only the success it was started
  for. A second request of the same kind in the same sheet also opens the
  wallet, which it did not.
- A request that failed before it reached the bridge, as it does offline, kept
  a CPU core busy for up to five seconds behind the operation sheet.
- The documentation of Retry says what it did not: it sends a new request, and
  a user who approves it after the wallet has signed the first one pays twice.

## 1.0.1 — 2026-09-15

A patch: no public API changed. Two additions are new types a consumer may
now name — `SSEEventParser.Limits` and `NativeEventSourceError` — and every
existing call compiles as before.

### Security

- Incoming bridge frames are now bound to the wallet the session was established
  with. The engine decrypted every frame with the key named in the frame's own
  `from` field and never compared it with the key pinned at connect, so anyone
  who knew the session's public client id — it is in the QR, in the connect link
  and in every request to the bridge — could answer a pending request with a
  forged result, re-pin the session to their own account, end it with a forged
  disconnect, or park the replay counter so the wallet's real disconnect was
  dropped. A frame from any other key is now refused before decryption, and a
  connect event is accepted only while a connect is actually in flight. Until the
  first connect event arrives nothing is pinned; that window is the protocol's
  own shape, and the bridges an app subscribes to are the parties it trusts to
  answer. (The vendored JavaScript SDK has the same weakness; this engine now
  deliberately departs from it here.)

- The SSE transport is bounded. A bridge that sent bytes without a newline, or
  an event that never ended, was held in memory in full and rescanned from the
  start on every chunk — unbounded memory and quadratic time, at the bridge's
  discretion. The parser now has ceilings (1 MiB per line and per event, 256
  bytes per id; `SSEEventParser.Limits`), the stream is closed when one is
  crossed, and lines are cut in the byte stream, so a multi-byte character split
  across chunks decodes whole. A refusal — any status outside 200..<300 — is
  reported as `NativeEventSourceError.httpStatus` and its body is never parsed;
  an `id:` inside a 403 page used to become the next `last_event_id`.
- A peer key of small order (all zeros, u = 1) is refused by the session crypto:
  the shared secret it yields does not depend on our key at all. TweetNaCl
  accepts such keys; libsodium refuses them, and so does this package now.

### Fixed

- A session record with an unsupported schema version or a counter outside its
  range is refused as corrupt instead of being run on. `nextRpcRequestId` at
  `Int.max` used to trap on the first request, at every launch.
- A wallet's event id written as a string (`"id":"7"`) is read on disconnect;
  it used to send the frame down the wrong branch, and the session outlived the
  wallet's decision to end it.
- A custom `ReturnStrategy.url` is percent-encoded before it rides inside a
  Telegram wallet's `startapp` payload; a raw `&` used to cut it in two.
- Error messages derived from a `URLError` no longer include the failing URL —
  for a bridge request that is the session's client id and the wallet's key,
  and it went wherever the host app sends an error's text.
- The JavaScriptCore engine no longer keeps every bridge it ever created alive:
  the storage blocks installed into the context held the bridge strongly, and
  the bridge holds the context.
- `disconnect()` ends the session locally even when the bridge cannot be reached
  or answers with an error. It used to throw before any teardown, leaving the
  secret in the Keychain and the session restorable at the next launch, so a
  bridge that was down — or refused disconnects — made the session impossible to
  end from the app. The notice to the wallet is still attempted first; if it
  fails, the error is thrown after the teardown, and the facade resets its
  observable state either way.
- A connect attempt that is cancelled, times out or is declined is now torn down
  in full: its SSE line is closed, its keypair and pending record are dropped.
  A wallet reply that arrives afterwards connects nothing, as the `timeout:`
  documentation already promised. Until now the line stayed open and a late
  Approve produced a connected, persisted session the app had given up on.
- A wallet reply without an `id` is no longer handed to the one request in
  flight while a cancelled request could still be the one it answers.
  Cancellation is local — the bridge cannot recall a delivered request — so a
  cancelled id is remembered until the wallet answers it or the session ends.
- Starting a connect clears the previous wallet's identity at once; a request
  issued while the new connect waits is refused instead of going out to the
  new bridge encrypted for the old wallet.
- A second wake during a pending QR connect closes the previous batch of
  bridge subscriptions instead of leaving it running for the life of the app.

## 1.0.0 — 2026-09-11

The first release whose public API is a promise: from here on, a change that
would break a consumer is a 2.0.0, not a footnote in a minor. Everything on the
pre-1.0 list is closed — the suite runs on the platform the package ships for,
the package builds under Swift 6, a request can be given a deadline, and a QR
connect no longer needs the bridge list spelled out. One name stays as it is,
knowingly: `opensWalletAutomatically` governs every jump into the wallet by
link, not only the automatic one; the name is narrower than the behaviour, and
it is kept because renaming it would cost every consumer a change for a word.

This release contains one change that can break a build: the new
`TonConnectError.timeout(after:)` case, described below. An exhaustive `switch`
over the error needs a new arm. It is the reason this is 1.0.0 and not 0.3.0.

### Added

- `TonConnectUI` extends `TonConnect` with `connectWithQR(items:timeout:)`, the
  "second device" QR connect with the bridges filled in from the wallet
  registry — the disk cache if there is one, otherwise the bundled snapshot,
  with a quiet network refresh for next time, exactly as the picker does. A
  second overload, `connectWithQR(wallets:items:timeout:)`, takes a list of
  registry entries you filtered yourself. `WalletsListEntry.sseBridgeURLs(of:)`
  is the helper both use, and the picker now uses it too. Until now an app that
  drew its own QR had to gather the bridge URLs by hand.

- An optional `timeout:` on every wallet round trip of `TonConnect` —
  `connect`, `connectWithQR`, `sendTransaction` and `signData`, both overloads.
  The default `nil` keeps the old contract: the call waits for the wallet for as
  long as it takes, and only cancelling the Task ends it. With a deadline the
  request is cancelled when it passes and the new `TonConnectError.timeout(after:)`
  is thrown; the operation state shows a connection problem with a Retry, and the
  retry runs under the same deadline. The clock covers the whole round trip,
  including the time a person spends in the wallet, so it is a budget of minutes,
  not seconds. Adding the enum case is the one source-breaking part: an
  exhaustive `switch` over `TonConnectError` needs a new arm.

- The test suite now runs on the iOS simulator in CI, alongside the macOS run.
  On macOS `#if canImport(UIKit)` removes `SystemWalletOpener` and the convenience
  initializer `TonConnect(manifestUrl:)` before the tests see them, so until now
  the package's entry point was never exercised by an automated test on the
  platform it ships for. Two tests are deliberately not run there: the Keychain
  spike (a package test bundle carries no entitlement, so every write fails with
  `errSecMissingEntitlement`) and a garbage-collection experiment whose premise
  the simulator's collector does not share.

### Changed

- The package builds in the Swift 6 language mode, and CI now checks that it
  keeps doing so. Until now a consumer compiling with strict concurrency saw
  44 errors: `NSLock.lock()`/`unlock()` around short critical sections in async
  code (now `withLock`), a mutable static behind a lock the compiler could not
  see, and two JavaScriptCore values captured by cancellation and storage
  closures. `Package.swift` stays at tools version 5.10, so nothing is required
  of consumers who are not there yet.

### Fixed

- The JavaScriptCore engine no longer hangs in `restoreConnection` when the
  collector runs before a storage read completes. The resolvers of the promise
  bridging a Swift storage read into JavaScript were held as
  `JSManagedValue(value:andOwner:)`, which JavaScriptCore keeps only while the
  value is reachable from the JS graph or from an owner registered through
  `addManagedReference` - and nothing referenced a promise's own resolve
  function. A timely collection freed it, the read never settled, and the SDK's
  restore waited forever; the iOS simulator hit this on every run. The resolvers
  are now held strongly for the duration of the read.

- A wallet reply without an `id` no longer leaves the operation waiting forever.
  Some wallets omit the `id` the spec requires; such a frame failed to decode and
  was dropped, so `sendTransaction` or `signData` never returned and the only way
  out was cancelling the task. The frame is now adopted when exactly one request
  is in flight, where there is nothing to confuse it with. With two or more in
  flight it is still dropped, deliberately: resolving the wrong operation is worse
  than resolving none. An `id` that is present but malformed is not repaired.

## 0.2.3 — 2026-08-09

No source changes. The README is what moved, and the README on the repository's
front page is read from the default branch — which is what a release is for here.

### Added

- A picture of the flow at the end of Quick start: picking a wallet, the QR for
  connecting from a second device, waiting for the wallet to confirm, and the
  transaction sent. It sits directly under the two calls that produce it, because
  that is where a reader asks what they get for them.
- A section saying what the package is for, and where it stops. A connection
  carries the user's address, a transaction request moves funds, signing proves
  ownership to a backend — but `sendTransaction` returns when the wallet reports
  that it signed and broadcast the message, so whether the transfer settled is a
  question for a node or an indexer. Any flow where the user receives something
  in exchange for payment needs that check on a server you control, and it is
  cheaper to read that here than to discover it.

### Changed

- The README banner.

## 0.2.2 — 2026-08-06

No source changes. Everything here either explains the package or governs the
repository around it, and most of it only takes effect once it reaches the
default branch — which is what this release is for.

### Added

- A security policy. It opens with what an attacker would be after — the
  session's secret key — and asks for private reports rather than public issues.
- Issue forms for bug reports and feature requests, asking for the version, the
  platform, the engine and the wallet up front, and warning against pasting
  session material into a public thread.
- A Dependabot configuration, mainly for the GitHub Actions the workflow pins.
- Coverage, measured in the job that already builds the package and reported on
  the run page. Deliberately not enforced: the SwiftUI views measure 0% because a
  unit test cannot render them, so a threshold over the whole package would track
  the size of the UI rather than the health of the tests.
- A banner at the top of the README.

### Changed

- The documentation now says what the stored session secret is — a Curve25519 key
  that both decrypts what the wallet sends and authenticates what goes back — and
  what the Keychain defaults were traded for. Not using the device-only
  accessibility is what lets a session survive a restore; the same property is
  what puts the secret into an encrypted backup that can be carried to another
  device. Both halves are stated, along with the way out for anyone who prefers
  the other side of that trade.

## 0.2.1 — 2026-08-05

### Added

- A Swift Package Index manifest, so the hosted documentation is generated for
  iOS rather than for the index's default platform. On macOS the `TonConnectSDK`
  archive is a single empty page — the target is one file behind
  `#if canImport(UIKit)` — and the entry point the README opens with,
  `TonConnect.init(manifestUrl:storage:)`, has nowhere to appear.

No source changes: this release exists so that the documentation hosted for a
tagged version is the documentation of the platform the package targets.

## 0.2.0 — 2026-08-05

### Added

- `TonConnect.sendTransaction(_:)` and `TonConnect.signData(_:)` gained an
  overload that takes a closure building the payload rather than the payload
  itself. A retry calls the closure again, so a `validUntil` minted for the first
  attempt does not reach the wallet already expired on the second — a retry lands
  minutes later often enough for that to matter, and the wallet's answer is a
  bare "declined" with nothing to explain it.
- `FakeEngine.lastSentTransaction` in `TonConnectConformance`, so a test can tell
  a replayed payload from a rebuilt one.
- An example app under `Examples/Demo`, exercising connect, session restore,
  send, the three sign flows and disconnect against a real wallet. CI builds it
  against the package in this repository, which makes it an integration test of
  the public API: a rename that would break a consumer goes red there first.

### Changed

- The value-taking `sendTransaction(_:)` and `signData(_:)` keep their previous
  behaviour and now delegate to the closure form with a constant. Their
  documentation states plainly what was implicit before: a retry resends the same
  payload, expiry included. Reach for the closure overload when the payload is
  time-dependent.
- `KeychainStorage.init(service:)` is deprecated on macOS. Nothing replaces it —
  the platform is not supported, and Swift has no attribute that says so. On
  macOS these calls reach the legacy file-based keychain, where the
  `kSecAttrAccessibleAfterFirstUnlock` the initializer documents has no effect.
  The data protection keychain is reachable only by code that can carry an
  entitlement, which a library cannot request on its own behalf.
- Requirements now read iOS 16+. macOS stays in `Package.swift` because
  `swift build`, `swift test` and DocC need a platform to run on, not because the
  flow works there.

### Fixed

- The session store no longer swallows write failures. Six writes ran as
  `try? await store.…`, so a Keychain that refused to store was indistinguishable
  from success until the session failed to come back at the next launch. Writes
  now go through one place that reports the failure to `os.Logger` under the
  subsystem `tonconnect-swift`.

## 0.1.0 — 2026-08-03

Initial release.
