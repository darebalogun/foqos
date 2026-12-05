# Plan: production Notification Service Extension for the iPad receiver

Status: built on feat/ipad-sync (2026-12-05), not yet tried on devices. Signed iOS tests, Mac tests,
an iPad simulator build and a signed device build all pass. Device trials reuse the spike matrix.
Basis: spike/nse-shield (`FoqosNSEShield/`, SPIKE.md) and the receiver core on feat/ipad-sync.

## What the spike established
- `CKDatabaseSubscription` with a visible alert (`title`, `alertBody`, `shouldSendMutableContent = true`)
  delivered 4/4 in about 3 s, and the NSE ran. `CKQuerySubscription` in zone `FoqosSync` delivered 0/4.
  The silent database subscription is the unreliable path.
- Database pushes carry no record fields, so the NSE fetches record `active` itself (needs the CloudKit
  container entitlement; expect CKError 10 for ~4 min after the capability is first added).
- Apply/lift inside the NSE takes 0.5–0.8 s.
- `AuthorizationCenter.authorizationStatus` reads `notDetermined` inside the NSE even though shielding
  works: never gate on it there.

## Target
- New target `FoqosNotificationService` (bundle `com.darebalogun.foqos.NotificationService`),
  iOS 17.6, `TARGETED_DEVICE_FAMILY = "1,2"`, embedded in the app.
- Entitlements: `iCloud.com.darebalogun.foqos` + CloudKit, `com.apple.developer.family-controls`,
  app group `group.com.darebalogun.foqos`. No KVS, no push entitlement (the app holds `aps-environment`).
- Info.plist: `NSExtensionPointIdentifier = com.apple.usernotifications.service`,
  principal class `$(PRODUCT_MODULE_NAME).NotificationService`.
- Provisioning via `xcodebuild -allowProvisioningUpdates` (new App ID + capabilities).

## Code reuse (no new sync logic in the extension)
The NSE runs exactly what the app runs: `IPadSyncEngine.sync(.notificationExtension)`.

Shared into the NSE target (synchronized-group membership exceptions):
- `ActiveSessionCloudRecord`, `IPadShieldPolicy`, `IPadSyncReceiver`, `IPadSyncEngine`,
  `ManagedSettingsIPadShieldApplier`, `IPadProfileSelectionStore`, `IPadSyncPush`.

Small refactors first, to keep the NSE's dependency set narrow:
1. Move `LiveActiveSessionCloudDatabase`, `SaveError` and `classify` out of
   `ActiveSessionCloudPublisher.swift` into `ActiveSessionCloudDatabase.swift`. That way the NSE doesn't
   pull in the publisher's `SharedData` and `ActiveProfileSyncStore` dependencies.
2. Move `sharedDefaults` (app-group `UserDefaults`) from `ActiveSessionSequence` into a tiny
   `IPadSyncDefaults`.

## Extension behaviour
`NotificationService.didReceive`:
1. If `IPadSyncPush.isActiveSessionPush(userInfo)` is false, deliver the content unchanged.
2. Otherwise build the live engine (local picks, app-group receiver store, configured unknown-state policy).
   Run `sync(.notificationExtension)`.
3. Rewrite the notification from the outcome using a pure, test-first `IPadSyncNotificationContent`:
   - title "Foqos"; body "Blocking apps" / "Apps unblocked" / "A session started, but no apps are picked on this iPad".
   - On a fetch failure the body is "Couldn't check iCloud"; the shield is left as it is.
   - `interruptionLevel = .passive`, `threadIdentifier = "foqos-sync"`, `relevanceScore = 0`.
4. `serviceExtensionTimeWillExpire`: deliver whatever content exists (the engine normally finishes in < 1 s).

The app clears delivered `foqos-sync` notifications when it comes to the foreground. The existing
`willPresent` delegate already suppresses non-warning banners while the app is open.

## Subscription change (app)
`IPadSyncPush.makeSubscription()` keeps the ID `foqos-active-session`. It switches to a visible alert:
`title`, `alertBody`, `shouldSendMutableContent = true`, and drops `shouldSendContentAvailable`.
Then a single delivery path (the NSE) runs whether the app is foreground, suspended or force-quit. Saving
it under the same ID replaces the old silent subscription. `didReceiveRemoteNotification` stays as a
harmless fallback. Launch, foreground and KVS triggers are unchanged.

Notification permission: visible pushes need notification authorization on the iPad.
The receiver screen asks for it outright (`.alert`), which is what Dare chose and what the spike proved.
It shows a warning row when notifications are off, because then only launch and foreground sync run.

## Concurrency
The app and the NSE are separate processes that share the receiver state in app-group defaults.
Ordering is by the record's sequence (`IPadShieldPolicy`), and apply/lift is idempotent. So a race at
worst repeats an apply. No locking is planned.

## Tests (test-first where pure)
- `IPadSyncNotificationContent` mapping for every engine result.
- Subscription builder: visible alert, mutable content, same ID, no content-available.
- `NotificationService` core as a small handler that takes an engine (fake reader) and returns content.
- Signed `make test` plus an iPad simulator build of the NSE target. Device trials reuse the spike matrix
  (foreground, background, force-quit, locked).

## Decisions (Dare, 2026-12-05)
- A quiet (passive) "Foqos: Blocking apps" entry in the iPad's Notification Center is OK.
- Ask for notification permission outright, not provisionally.

## As built (differences from the plan)
- `ActiveSessionCloudError` (new file `ActiveSessionCloudDatabase.swift`) holds the error cases, `classify`
  and the container ID. The publisher keeps `SaveError` as a typealias, so its API is unchanged.
- The extension target also compiles `FoqosShared/ActiveProfileSyncRecord.swift` (for its `State`).
- Pushes that change nothing still show an entry (they can't be dropped). The text then reports the shield
  already in place: "Blocking apps" or "Apps unblocked".
- While the app is open, `willPresent` also runs a sync so the screen shows what the extension applied.
  The controller now reads the shield state back from the shared store after every sync.
- `IPadSyncEngine.liveReceiver()` builds the engine over the iPad's own picks for both the app and the extension.

## Change-token fetch (2026-12-05, after the device trials)
Device trials: each push that arrived worked (about 1 s, even force-quit), but database-subscription pushes
stopped after a few (2/10 force-quit, 5/10 backgrounded 10+ min). The likely cause is that the iPad read
record `active` directly instead of consuming changes, so CloudKit throttled further pushes.

The iPad's reader is now `ActiveSessionChangeReader`, used by both the app and the extension through
`IPadSyncEngine.live`. It works like this:
- It runs `databaseChanges(since:)` with the saved database token. Then it runs
  `recordZoneChanges(inZoneWith:since:)` for `FoqosSync`, but only when the database reports that zone
  changed, or when there's no zone token yet. Both follow `moreComing` to the end.
- It saves the tokens and the last `active` record (archived) in the app group, under
  `ipadSync.changes.databaseToken`, `ipadSync.changes.zoneToken` and `ipadSync.changes.activeSessionRecord`.
  When nothing changed, it returns the saved record, so the engine behaves as before.
- An expired token is cleared and the fetch is retried from scratch. A deleted zone, or a zone that doesn't
  exist yet, clears the zone token and the saved record.
- The database token only advances after the zone has been read.

The iPhone publisher is unchanged.

## Safety net for rate-limited pushes (2026-12-05)
The device check showed change tokens don't lift the cut-off. CloudKit allows about five visible pushes per
burst, then sends nothing for roughly 13–19 minutes. The tokens stay, and missed pushes get corrected by
re-checking:
- At launch and every time the app comes to the foreground (already in place).
- With a `BGAppRefreshTask` `com.darebalogun.foqos.ipadSyncRefresh`, registered on iPad only. It's scheduled
  at launch, on entering the background and after each run, with the earliest start 15 minutes later. iOS
  decides the real timing, and it doesn't run for an app the user force-quit. The task runs
  `IPadSyncController.sync(.backgroundRefresh)`.
