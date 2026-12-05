import SwiftData

// SwiftData's default configuration uses the primary App Group in both targets.
// Keep the existing configuration so the app continues opening the same store.
enum FoqosModelContainer {
  static func make() throws -> ModelContainer {
    // `cloudKitDatabase: .none`: once the target has a CloudKit container entitlement, the default
    // (.automatic) turns on SwiftData CloudKit mirroring, which these models don't support and
    // which crashes at launch. Everything else matches the default configuration (same store).
    try ModelContainer(
      for: BlockedProfileSession.self, BlockedProfiles.self,
      configurations: ModelConfiguration(cloudKitDatabase: .none))
  }
}
