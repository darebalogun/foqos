import Foundation

/// Applies or lifts the iPad's shield. Implemented over ManagedSettings in the app and by fakes in
/// tests. `shield` returns false when the iPad has no local app selection for the profile.
protocol IPadShieldApplying {
  /// Applies the iPad's app picks for the profile plus the synced website rules. Returns false when
  /// there is nothing to apply (no picks and no website rules).
  func shield(profileId: UUID, web: IPadWebRules, apps: IPadSyncedApps) -> Bool
  func lift()
}

protocol IPadSyncReceiverStore {
  func load() -> IPadSyncReceiverState?
  func save(_ state: IPadSyncReceiverState)
}

struct IPadSyncReceiverState: Codable, Equatable {
  let lastApplied: IPadSyncMarker
  let shieldedProfileId: UUID?
  /// Website rules in force, so failing closed can re-apply them. Nil in state saved before
  /// website sync.
  var shieldedWeb: IPadWebRules? = nil
  /// Synced apps in force (experimental app sync). Nil when none, and in older saved state.
  var shieldedApps: IPadSyncedApps? = nil
}

/// What to do with an update the iPad can't understand (for example a state added by a newer
/// iPhone build). Dare chose fail closed (2026-12-05), so `shieldLastProfile` is the default.
enum IPadUnknownStatePolicy: String, Codable {
  /// Leave the shield as it is.
  case keepCurrent
  /// Fail open: lift the shield.
  case lift
  /// Fail closed: re-apply the last shielded profile, if any.
  case shieldLastProfile
}

/// The iPad's receive path, independent of how it was woken (silent push, notification extension,
/// launch, foreground). It only reacts to the iPhone's CloudKit record: it never publishes and never
/// ends a session. KVS changes should trigger a CloudKit fetch rather than be applied directly,
/// because the KVS record is gated on Mac sync and would read as inactive for iPad-only profiles.
final class IPadSyncReceiver {
  enum Outcome: Equatable {
    case shielded(UUID)
    case lifted
    case missingSelection(UUID)
    case skippedStale
    case unchanged
  }

  private let applier: IPadShieldApplying
  private let store: IPadSyncReceiverStore
  private let unknownStatePolicy: IPadUnknownStatePolicy
  private let now: () -> Date

  init(
    applier: IPadShieldApplying,
    store: IPadSyncReceiverStore,
    unknownStatePolicy: IPadUnknownStatePolicy = .shieldLastProfile,
    now: @escaping () -> Date = Date.init
  ) {
    self.applier = applier
    self.store = store
    self.unknownStatePolicy = unknownStatePolicy
    self.now = now
  }

  /// `force` re-applies even a stale or duplicate update, for example after the user picks apps
  /// for a profile on the iPad.
  @discardableResult
  func receive(_ record: ActiveSessionCloudRecord, force: Bool = false) -> Outcome {
    let last = store.load()
    guard force || IPadShieldPolicy.shouldApply(record.marker, after: last?.lastApplied, now: now())
    else { return .skippedStale }

    switch IPadShieldPolicy.action(for: record) {
    case .shield(let profileId):
      if applier.shield(profileId: profileId, web: record.web, apps: record.apps) {
        store.save(
          IPadSyncReceiverState(
            lastApplied: record.marker, shieldedProfileId: profileId,
            shieldedWeb: record.web.blocksAnything ? record.web : nil,
            shieldedApps: record.apps.blocksAnything ? record.apps : nil))
        return .shielded(profileId)
      }
      applier.lift()
      store.save(IPadSyncReceiverState(lastApplied: record.marker, shieldedProfileId: nil))
      return .missingSelection(profileId)
    case .lift:
      applier.lift()
      store.save(IPadSyncReceiverState(lastApplied: record.marker, shieldedProfileId: nil))
      return .lifted
    }
  }

  /// For a fetched record that failed to decode. Ordering can't be checked, so the configured
  /// policy decides; the last applied marker is kept. `profileIdHint` is the record's profile when
  /// it could still be read: failing closed shields that profile first, then the last one shielded.
  @discardableResult
  func receiveUndecodable(profileIdHint: UUID? = nil) -> Outcome {
    let last = store.load()
    switch unknownStatePolicy {
    case .keepCurrent:
      return .unchanged
    case .lift:
      applier.lift()
      if let last {
        store.save(IPadSyncReceiverState(lastApplied: last.lastApplied, shieldedProfileId: nil))
      }
      return .lifted
    case .shieldLastProfile:
      for profileId in [profileIdHint, last?.shieldedProfileId].compactMap({ $0 }) {
        // Website rules are only known for the profile that was last shielded.
        let isLast = profileId == last?.shieldedProfileId
        let web = isLast ? (last?.shieldedWeb ?? .none) : .none
        let apps = isLast ? (last?.shieldedApps ?? .none) : .none
        guard applier.shield(profileId: profileId, web: web, apps: apps) else { continue }
        store.save(
          IPadSyncReceiverState(
            lastApplied: last?.lastApplied
              ?? IPadSyncMarker(sequence: nil, updatedAt: .distantPast),
            shieldedProfileId: profileId, shieldedWeb: web.blocksAnything ? web : nil,
            shieldedApps: apps.blocksAnything ? apps : nil))
        return .shielded(profileId)
      }
      return .unchanged
    }
  }
}

struct UserDefaultsIPadSyncReceiverStore: IPadSyncReceiverStore {
  static let storeKey = "ipadSync.receiverState"

  let defaults: UserDefaults

  func load() -> IPadSyncReceiverState? {
    guard let data = defaults.data(forKey: Self.storeKey) else { return nil }
    return try? JSONDecoder().decode(IPadSyncReceiverState.self, from: data)
  }

  func save(_ state: IPadSyncReceiverState) {
    guard let data = try? JSONEncoder().encode(state) else { return }
    defaults.set(data, forKey: Self.storeKey)
  }
}
