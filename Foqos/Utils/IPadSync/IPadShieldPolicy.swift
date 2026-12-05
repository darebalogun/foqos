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

  /// How far ahead of this device's clock a stored timestamp may be before it is treated as skew.
  static let futureTolerance: TimeInterval = 5 * 60

  /// KVS and CloudKit both deliver each update, possibly out of order. Only strictly newer updates
  /// apply, so a duplicate or stale copy can't undo a later change. Timestamps compare at
  /// millisecond precision because CloudKit stores dates in milliseconds while KVS JSON keeps the
  /// full value. If the last applied timestamp is far in the future (the iPhone clock was ahead and
  /// has since been corrected), it is distrusted so the iPad can't get stuck.
  static func shouldApply(updatedAt: Date, lastAppliedAt: Date?, now: Date = Date()) -> Bool {
    guard let lastAppliedAt else { return true }
    if lastAppliedAt.timeIntervalSince(now) > futureTolerance { return true }
    return milliseconds(updatedAt) > milliseconds(lastAppliedAt)
  }

  private static func milliseconds(_ date: Date) -> Int64 {
    Int64((date.timeIntervalSince1970 * 1000).rounded(.down))
  }
}
