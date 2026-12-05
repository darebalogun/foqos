import FamilyControls
import Foundation

/// Whether the iPad uses the app picks synced from the iPhone. A device test on 2026-12-05 (same
/// Apple ID) showed an iPhone-picked token decoding on the iPad and shielding the app, so syncing
/// is the default; `localPicks` is a kill switch for trials (`-ipadAppSyncMode localPicks`).
enum IPadAppSyncMode: String, CaseIterable {
  case localPicks
  case syncedSelection

  /// App-group key, so the notification extension sees the same mode as the app.
  static let storeKey = "ipadSync.appSyncMode"
  /// Launch argument for trials: `-ipadAppSyncMode localPicks`.
  static let launchArgumentKey = "ipadAppSyncMode"

  static func current(defaults: UserDefaults? = IPadSyncDefaults.shared) -> IPadAppSyncMode {
    defaults?.string(forKey: storeKey).flatMap(IPadAppSyncMode.init) ?? .syncedSelection
  }

  /// Copies a launch-argument mode into the app group. Call at app launch.
  static func adoptLaunchArgument(
    from launch: UserDefaults = .standard, into shared: UserDefaults? = IPadSyncDefaults.shared
  ) {
    guard let raw = launch.string(forKey: launchArgumentKey), IPadAppSyncMode(rawValue: raw) != nil
    else { return }
    shared?.set(raw, forKey: storeKey)
  }
}

/// Picks the FamilyActivitySelection the iPad shields with: the iPhone's synced picks plus any
/// extra picks made on the iPad. If the synced picks don't decode, the iPad's own picks still
/// apply. Whether a decoded token really shields can't be detected here (ManagedSettings ignores
/// unknown tokens), so the iPad's picks stay as a backup rather than being replaced.
enum IPadAppSelectionResolver {
  enum Source: Equatable {
    case synced
    case local
    case both
    case none
  }

  struct Resolved {
    let selection: FamilyActivitySelection
    let source: Source
  }

  static func resolve(mode: IPadAppSyncMode, synced: Data?, local: FamilyActivitySelection?)
    -> Resolved
  {
    let decoded =
      mode == .syncedSelection
      ? synced.flatMap { try? JSONDecoder().decode(FamilyActivitySelection.self, from: $0) } : nil
    switch (decoded, local) {
    case (let synced?, let local?):
      var union = synced
      union.applicationTokens.formUnion(local.applicationTokens)
      union.categoryTokens.formUnion(local.categoryTokens)
      union.webDomainTokens.formUnion(local.webDomainTokens)
      return Resolved(selection: union, source: .both)
    case (let synced?, nil):
      return Resolved(selection: synced, source: .synced)
    case (nil, let local?):
      return Resolved(selection: local, source: .local)
    case (nil, nil):
      return Resolved(selection: FamilyActivitySelection(), source: .none)
    }
  }
}
