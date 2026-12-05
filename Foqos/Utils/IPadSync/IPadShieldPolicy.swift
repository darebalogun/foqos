import Foundation

enum IPadShieldAction: Equatable {
  case shield(profileId: UUID)
  case lift
}

/// Pure mapping from a synced session state to what the iPad receiver does. The iPad only reacts;
/// it never publishes state or ends a session.
enum IPadShieldPolicy {
  static func action(for state: ActiveProfileSyncRecord.State, profileId: UUID?) -> IPadShieldAction
  {
    switch state {
    case .active:
      guard let profileId else { return .lift }
      return .shield(profileId: profileId)
    case .breakActive, .paused, .inactive:
      return .lift
    }
  }

  static func action(for record: ActiveSessionCloudRecord) -> IPadShieldAction {
    action(for: record.state, profileId: record.profileId)
  }

  static func action(for record: ActiveProfileSyncRecord) -> IPadShieldAction {
    action(for: record.state, profileId: record.profileId)
  }

  /// KVS and CloudKit both deliver each update, possibly out of order. Only strictly newer
  /// updates are applied, so a duplicate or stale copy can't undo a later change.
  static func shouldApply(updatedAt: Date, lastAppliedAt: Date?) -> Bool {
    guard let lastAppliedAt else { return true }
    return updatedAt > lastAppliedAt
  }
}
