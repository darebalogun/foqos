import Foundation

/// An app chosen on this Mac to be blocked during a profile's session.
/// Stored per Mac only; bundle IDs are never synced between devices.
struct BlockedApp: Codable, Equatable, Hashable {
  let bundleId: String
  let name: String
}

/// Per-profile app lists for this Mac, plus the profiles the Mac has seen in sync records.
struct AppBlockLists: Codable, Equatable {
  struct Profile: Codable, Equatable {
    let profileId: UUID
    var profileName: String
    var apps: [BlockedApp]
  }

  static let defaultsKey = "appBlockLists.v1"

  private(set) var profiles: [Profile] = []

  func apps(for profileId: UUID) -> [BlockedApp] {
    profiles.first { $0.profileId == profileId }?.apps ?? []
  }

  /// Adds a profile seen in a sync record, or refreshes its name. Never touches its apps.
  mutating func rememberProfile(id: UUID, name: String) {
    if let index = profiles.firstIndex(where: { $0.profileId == id }) {
      profiles[index].profileName = name
    } else {
      profiles.append(Profile(profileId: id, profileName: name, apps: []))
    }
  }

  mutating func setApps(_ apps: [BlockedApp], for profileId: UUID, profileName: String? = nil) {
    var seen = Set<String>()
    let cleaned =
      apps
      .filter { seen.insert($0.bundleId.lowercased()).inserted }
      .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }

    if let index = profiles.firstIndex(where: { $0.profileId == profileId }) {
      profiles[index].apps = cleaned
      if let profileName {
        profiles[index].profileName = profileName
      }
    } else {
      profiles.append(
        Profile(profileId: profileId, profileName: profileName ?? "Profile", apps: cleaned))
    }
  }

  static func decode(_ data: Data?) -> AppBlockLists {
    guard let data, let lists = try? JSONDecoder().decode(AppBlockLists.self, from: data) else {
      return AppBlockLists()
    }
    return lists
  }
}

enum AppBlockPolicy {
  /// Apps that must stay usable so the Mac remains operable and Foqos can be repaired.
  static let protectedBundleIds: Set<String> = [
    "com.apple.finder",
    "com.apple.dock",
    "com.apple.loginwindow",
    "com.apple.systemuiserver",
    "com.apple.systempreferences",
  ]

  /// Lowercased bundle IDs to block for the synced record. Only an `active` record with a
  /// profile ID blocks apps; breaks, pauses, inactive and missing records lift the block.
  /// Allow mode only affects websites, so it still blocks the profile's apps.
  static func blockedBundleIds(
    record: ActiveProfileSyncRecord?,
    lists: AppBlockLists,
    ownBundleId: String? = Bundle.main.bundleIdentifier
  ) -> Set<String> {
    guard let record, record.state == .active, let profileId = record.profileId else {
      return []
    }

    var protected = protectedBundleIds
    if let ownBundleId {
      protected.insert(ownBundleId.lowercased())
    }

    return Set(
      lists.apps(for: profileId)
        .map { $0.bundleId.lowercased() }
        .filter { !protected.contains($0) }
    )
  }

  static func shouldBlock(bundleId: String?, in blocked: Set<String>) -> Bool {
    guard let bundleId else {
      return false
    }
    return blocked.contains(bundleId.lowercased())
  }
}
