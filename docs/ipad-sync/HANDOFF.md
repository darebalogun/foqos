# Handoff: iPad lock driven by iPhone NFC tap (Foqos fork)

Owner: Dare · Created: 2026-12-05 · Upstream base: `awaseem/foqos` @ `9810b16` ("Release iOS 2.5.3")

## Goal
Tapping the NFC tag with the **iPhone** starts/stops a Foqos session, and the **iPad** applies/lifts a
Screen Time shield for the same profile. The iPad never needs NFC. Mirror how the existing
"Sync to Mac" feature works, but block **apps** (ManagedSettings) on iPad, not just domains.

Non-goal (v1): iPad starting/stopping sessions. The iPad is a **receiver only**.

## How Mac sync works today (verified in code)
- Publisher: `Foqos/Utils/ActiveProfileSyncStore.swift`
  - Writes a JSON `ActiveProfileSyncRecord` to `NSUbiquitousKeyValueStore.default`, key `activeProfileSyncRecord`.
  - Only publishes an active record when `profile.enableMacSync == true`; otherwise publishes `state: .inactive`.
  - Called from `StrategyManager.swift` (lines ~81, 629, 654, 700, 718, 936) and `TimerActivityUtil.swift:47`.
- Record: `FoqosShared/ActiveProfileSyncRecord.swift` — `profileId, profileName, sessionId, domains,
  domainMode (allowOnly|block), state (active|breakActive|inactive|paused), updatedAt`. **No app tokens.**
- Receiver: `FoqosMac/FoqosMacController.swift` — observes `didChangeExternallyNotification`, decodes,
  applies domain rules via a Network Extension content filter (`FoqosFilter`). Mac app is a menu-bar
  app that is always running, so it always receives KVS changes.
- KVS identifier (both iOS and Mac entitlements): `$(TeamIdentifierPrefix)dev.ambitionsoftware.foqos`.
- iOS app blocking: `Foqos/Utils/AppBlockerUtil.swift` (`activateRestrictions(for:)`,
  `deactivateRestrictions()`, `deactivateRestrictionsForBreak(for:)`) via `ManagedSettingsStore`.
- Build settings: main `foqos` target is **`TARGETED_DEVICE_FAMILY = 1` (iPhone only)**, iOS 17.6.
  Shield/widget/monitor extensions are already `1,2`. `UIBackgroundModes` = `fetch, processing`.

## Hard constraints (read before designing)
1. **Signing/KVS:** iPhone and iPad must share the same team + KVS identifier. The App Store Foqos
   (Ali's team `YR54789JNV`) writes to *his* KVS container — a self-signed iPad build can't read it.
   → You must build and run **both** the iPhone and iPad apps from this fork under your own team
   (and replace the App Store install on the iPhone). Change `DEVELOPMENT_TEAM`, bundle IDs, app group
   `group.dev.ambitionsoftware.foqos`, and KVS id to your own namespace.
2. **App tokens do travel on one Apple ID (verified 2026-12-05, overturns the original assumption).**
   An iPhone-picked token decoded and shielded on the iPad: YouTube, and also Reddit, which was never
   picked on the iPad. The iPhone now sends the profile's `FamilyActivitySelection` in the CloudKit
   record (`appSelection`, optional bytes). The iPad shields the iPhone's picks plus any extra picks made
   on the iPad, and falls back to its own picks if the synced data doesn't decode. To compare in trials,
   `-ipadAppSyncMode localPicks` turns syncing off. Option B (a bundle-ID catalog) is parked on the local
   branch `feat/ipad-app-sync`.
3. **Family Controls entitlement:** development builds on your own devices should work with the
   development entitlement; App Store/TestFlight distribution requires Apple's approval of the
   distribution entitlement (assumption — confirm in your developer account).
4. **Background delivery is the #1 risk.** KVS `didChangeExternally` fires only while the app is running;
   iOS won't reliably wake a suspended iPad app for KVS. The Mac avoids this by being always-on.
   Shields persist once applied, so the problem is *latency to lock/unlock while the iPad app is suspended*.

## Recommended architecture
**Same app, universal binary, iPad "receiver mode"** (rather than a new target):
- Set main `foqos` target `TARGETED_DEVICE_FAMILY = "1,2"`. Same bundle ID → same KVS/app group,
  shield extensions already support iPad.
- At launch: if `NFCReaderSession.readingAvailable == false` (or `UIDevice.current.userInterfaceIdiom == .pad`),
  show `IPadReceiverView` instead of the normal home UI.
- **Publisher changes (iPhone):**
  - Add `enableIPadSync: Bool` to `BlockedProfiles` (+ `SharedData.ProfileSnapshot`) alongside `enableMacSync`.
    Keep Mac behavior unchanged.
  - Publish a second KVS key `profileCatalog` = `[ {profileId, name, enableIPadSync} ]` whenever profiles change,
    so the iPad can list profiles to configure.
  - Ensure the active record is published when *either* Mac or iPad sync is on. Consider a separate key
    (`activeProfileSyncRecord.v2`) or additive fields so the shipped Mac app keeps decoding (decoder already
    tolerates missing fields — keep it additive).
- **Receiver (iPad):**
  - `IPadSyncController` (mirror `FoqosMacController`): observe KVS, decode record, look up local
    selection for `profileId`, call `AppBlockerUtil`-style activate/deactivate. Map states:
    `active → shield`, `breakActive|paused|inactive → lift`. Never publish to `activeProfileSyncRecord` from iPad.
  - Local store (SwiftData or app-group JSON): `profileId → FamilyActivitySelection (+ domains)`.
  - Re-evaluate on: launch, foreground, KVS change, `BGAppRefreshTask`.
- **Background wake (spike first):** if KVS latency is unacceptable, add a CloudKit private-DB record
  `ActiveSession` written by the iPhone + `CKDatabaseSubscription` silent push on iPad
  (`remote-notification` background mode). Keep KVS as the fallback.

## Milestones (do in order; each ends with a demo on real devices)
0. **Fork & sign:** `gh repo fork awaseem/foqos --remote` (adds your fork as `origin`, upstream as `upstream`),
   branch `feat/ipad-sync`. Re-namespace team/bundle/app group/KVS. Build + run iPhone app from Xcode.
1. **Spike: delivery latency.** Throwaway iPad build that logs KVS changes with timestamps in fore/background/
   locked/after-reboot. Record results in `docs/ipad-sync/SPIKE.md`. Decide KVS-only vs CloudKit push.
2. **Spike: FamilyControls on iPad.** `AuthorizationCenter.requestAuthorization(for: .individual)` on iPad,
   pick apps, apply shield. Confirm assumption #2 (try decoding an iPhone-encoded token on iPad; expect failure).
3. **Universal build + receiver mode UI** (profile list from `profileCatalog`, per-profile picker, status).
4. **Publisher:** `enableIPadSync` toggle in profile editor + `profileCatalog` publish. Mac sync unaffected.
5. **Receiver logic** + state mapping + re-evaluation hooks.
6. **Background path** chosen in milestone 1.
7. **Hardening:** iPad Screen Time → Content & Privacy → don't allow deleting apps (deleting Foqos lifts shields);
   behavior when iCloud signed out: **fail closed** (decided 2026-12-05, see below).

## Acceptance criteria
- Tag tap on iPhone → iPad shields selected apps within target latency (set after spike; aim ≤ 60s
  foregrounded, best-effort backgrounded) and lifts on unlock tap.
- iPhone-only users and Mac sync behave exactly as before.
- iPad cannot end a session by itself.
- Unit tests for record encoding/decoding back-compat and state → action mapping (`foqosTests`, `FoqosMacTests`
  patterns). `make lint` clean.

## Useful commands
- `make help` · `make build` · `make lint` / `make lint-fix` · `make mac-test`
- iPad sim: `xcodebuild -project foqos.xcodeproj -scheme foqos -destination 'platform=iOS Simulator,name=iPad Pro 13-inch (M4)' build`
  (FamilyControls/NFC/KVS need real devices for meaningful tests.)

## Decisions (Dare, 2026-12-05)
- **Fail closed.** When the iPad can't learn the iPhone's state, it keeps blocking:
  - Fetch fails (offline, iCloud signed out, CloudKit error): the shield is left exactly as it is.
  - No record or no zone yet: nothing changes.
  - Record it can't understand (for example a state from a newer iPhone build): the default
    `IPadUnknownStatePolicy.shieldLastProfile` shields the profile named on the record if it can still be
    read and has picks on this iPad, otherwise re-applies the last shielded profile, otherwise changes nothing.
  - Only a readable `inactive` record from the iPhone lifts the shield.
- **Personal fork only**, no upstream PR to awaseem/foqos. Record changes stay additive anyway, because the
  Mac sync reads the same KVS record (invariant 1).

- **Website sync** (decided 2026-12-05). Each iPad-sync profile's websites sync to the iPad as plain domain
  strings, together with its allow/block mode. This is a deliberate exception to "profileId + state only".
  App tokens are still never synced.
  - They travel in the CloudKit `ActiveSession` record as optional fields `domains` (list) and `domainMode`.
    Older records decode as having no website rules. The Mac's KVS record is unchanged.
  - The iPad applies them with `webContent.blockedByFilter`, mapped the same way as on the iPhone. This
    happens alongside the iPad's app picks, in both the app and the notification extension. A profile with
    websites but no app picks still blocks the websites.
  - Before a TestFlight or App Store build, deploy the new CloudKit fields to the Production schema.
  - The profile editor is locked while a session runs (`isBlocking`), so websites can't change mid-session.
- **Websites picked in Apple's picker can't reach the Mac** (checked on Dare's real picks, 2026-12-05). They
  arrive as encrypted tokens with no readable names. Only typed Blocked Domains sync to the Mac:
  - When Mac sync is on, a hint under the picker says so.
  - One-tap common sites next to Blocked Domains add typed domains, which block on all three devices.
  - `FilterRules.normalize` (Mac filter, Mac record, iPad record) lowercases, keeps the host of a pasted URL,
    and drops a leading `www.`, so www.youtube.com also covers youtube.com. The iPhone's own web filter
    still uses the domains exactly as typed.

## Open questions for Dare
- Which iPad model / iPadOS version?
