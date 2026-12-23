# Alphabetix

Alphabetix assigns a letter to each local Gregorian date. January 1, 2020 is A,
January 26 is Z, and January 27 starts the next cycle. The cycle continues across
year boundaries and includes leap days.

## Run

Open `Alphabetix.xcodeproj` with Xcode 26 or later (Swift 6). Select the
**Alphabetix** scheme and an iPhone or iPad simulator. For the companion,
select **Alphabetix Watch App** and a paired Watch simulator. Minimum versions
are iOS 16.2 and watchOS 9.1. Both targets use the same calendar source.

For physical devices, select the same Apple development team for both targets.
The project retains the original `com.MICharisma.Alphabetix` identifier. If you
don't control that identifier, set the project-level `ALPHABETIX_BUNDLE_ID`
in both configurations to one you own. The Watch bundle and companion
identifiers derive from it. Changing the identifier creates a separate install
with separate preferences.

## Use

- Tap a day to inspect its letter, the month heading to jump, or **Today**
  to return. The 26 dots mark the selected letter's position in the cycle.
- The sliders button opens settings for reminders, the power letter, and
  system, light, or dark appearance. A power letter highlights matching dates.
  The iOS app keeps
  preferences on the device and reads the original theme and power letter keys.
- Enable reminders to receive the day's letter at local midnight and noon.
  Previously authorized installs retain reminders. Each activation fills the
  remaining slots for today and the next 29 days, up to 59 future notifications.
  Reopen the app within that window to keep receiving reminders. Turning them
  off removes pending Alphabetix requests. No server or background service runs.
- On iOS 26 and later, the controls use Liquid Glass. Earlier releases use
  system materials. On the Duo, the letter and month share a row at 610 points
  of available width or more. Narrow windows stack them, with a shorter header
  on the outer display. Accessibility text sizes also use the stacked layout.

## My space and sync

For local UI testing, run the Rails demo on `127.0.0.1:3210`, then choose
**Settings → My space · iPhone sync → Try a test account** in a Debug simulator.
Each tap creates a new development customer. To share an existing web preview,
use its pairing code instead. Release builds omit the shortcut.

In **Settings → My space · iPhone sync**, use phone registration, Sign in
with Apple, a verified email recovery code or an existing web pairing code.
Link methods on the web while signed in to keep a single account.
The Debug simulator connects to localhost; with Rails in local preview mode,
use `+1 202 555 0126` and enter the displayed test code. A verified phone
enables independent text preferences. Change the time zone on the website.
Device builds use the Sign in with Apple entitlement. Enable the capability
on the App ID and configure the matching Rails `APPLE_SIGN_IN_BUNDLE_ID`.
No Twilio or Apple private keys belong in the app.

Run the Rails app on `127.0.0.1:3210` for Debug simulator builds. Create an
account on the website and use **My space → Get pairing code**. In the phone's
settings, open **My space · iPhone sync** and enter the code. One iPhone can
be connected at a time. Credentials are kept in the device-only Keychain.
Refresh when switching devices. Edits to the same entry require the current
version; copy a conflicting draft before reloading. Disconnecting restores
the previous local power letter. Journal dates follow the calendar selection.

Device and Release builds default to `alphabetix-railway-proxy.jonivision.workers.dev`
over HTTPS. Override `ALPHABETIX_HOST` with a hostname without a scheme or path.
For sandbox testing, disable Xcode's local StoreKit configuration,
use a sandbox account and point at a non-production Rails server configured for
Sandbox. Product IDs are `alphabetix.freestyle.standard` and `alphabetix.freestyle.deluxe`.

## Play a freestyle

Tap **Freestyles** next to the booking button. **Public** lists opt-in
deliveries without signing in. **Mine** uses the linked customer's delivered
orders, including private ones. Pull to refresh. Tap a letter to play; audio
has seek, pause and ten-second skips, and video uses native AVKit controls.
Playback waits for a temporary download, which is removed on leaving the
player. Saving or sharing a copy is independent of gallery publication.

For the optional playback integration test, deliver public W audio and private
V video to a disposable local account. Set `TEST_RUNNER_ALPHABETIX_VIEWER_CODE`
to its pairing code for `xcodebuild test`. The test checks the public list,
authorization, video playback and temporary file removal.

## Test a Freestyle booking

In Xcode, run **Alphabetix** in Debug on an iPhone simulator. The shared scheme
selects `Freestyles.storekit` under Edit Scheme → Run → Options. This local
catalog works without a paid Apple Developer membership or App Store Connect.
Launching a standalone build with `simctl` does not attach the catalog.

Choose **Book a Freestyle**, select Alphabetix Freestyle ($50 USD) or Deluxe
Freestyle ($150 USD), pick A–Z, and optionally enter a note. The initial letter
comes from the selected calendar day. The purchase is for a freestyle, not a
time slot. Each product is a consumable, so repeat purchases are possible.

Standalone simulator checkout saves a local test history. When paired with a
development server in demo mode, verified simulator purchases also go to its
demo studio. Use fictional notes. Delivery defaults to private; account owners
can change visibility and download delivered files in My space.

To test automatically, run **Product → Test** with an iOS 17+ simulator.
The hosted test uses `SKTestSession` and clears the simulator's local StoreKit
transactions. Use a dedicated simulator for tests.

Before taking real orders, confirm the payment rules for the actual delivery
format, activate developer membership and paid agreements for App Store sales,
configure products and supported price points in App Store Connect, and validate
the signed purchase against Rails in Sandbox. The Rails booking UUID is sent
as `appAccountToken`. StoreKit transactions finish after the server acknowledges
verification. Reopen the form on the original account to retry unfinished orders.

## Verify

Run from this directory with Xcode selected:

```sh
swift test
xcodebuild -project Alphabetix.xcodeproj -scheme Alphabetix \
  -destination 'generic/platform=iOS Simulator' CODE_SIGNING_ALLOWED=NO build
```

If `xcode-select` points to Command Line Tools, prefix the commands with
`DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer`.
Swift Testing covers the Foundation calendar and reminder plan. The iOS build
also compiles and embeds the Watch app.

Before distribution, test notification permission, delivery and cancellation
on a device. Check the letter on a paired Watch after midnight, and verify
signing and archive validation with the intended Apple team.
