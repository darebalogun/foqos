import Foundation

/// Ordering identity of a delivered update: the publisher's sequence when present, else its clock.
struct IPadSyncMarker: Codable, Equatable {
  let sequence: Int64?
  let updatedAt: Date
}

/// A profile's website rules, synced from the iPhone as plain domain strings (Dare's deliberate
/// exception to identity-and-state only; app tokens are still never synced). `allowOnly` blocks
/// every site except `domains`; `block` blocks just `domains`.
struct IPadWebRules: Codable, Equatable {
  typealias Mode = ActiveProfileSyncRecord.DomainMode

  let domains: [String]
  let mode: Mode

  static let none = IPadWebRules(domains: [], mode: .block)

  var blocksAnything: Bool { mode == .allowOnly || !domains.isEmpty }
}

/// The iPhone profile's app picks (FamilyActivitySelection, JSON-encoded opaque tokens), sent so
/// the iPad needn't pick apps itself. Only between devices on the same Apple ID.
struct IPadSyncedApps: Codable, Equatable {
  let selectionData: Data?

  static let none = IPadSyncedApps(selectionData: nil)

  var blocksAnything: Bool { selectionData != nil }
}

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

  /// Orders by sequence when both updates carry one (immune to iPhone clock changes); otherwise
  /// falls back to the timestamp rule above.
  static func shouldApply(
    _ incoming: IPadSyncMarker, after last: IPadSyncMarker?, now: Date = Date()
  )
    -> Bool
  {
    guard let last else { return true }
    if let incomingSequence = incoming.sequence, let lastSequence = last.sequence {
      return incomingSequence > lastSequence
    }
    return shouldApply(updatedAt: incoming.updatedAt, lastAppliedAt: last.updatedAt, now: now)
  }

  private static func milliseconds(_ date: Date) -> Int64 {
    Int64((date.timeIntervalSince1970 * 1000).rounded(.down))
  }
}
