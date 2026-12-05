import CloudKit
import FamilyControls
import Foundation
import OSLog

/// Read side of the private database, used by the iPad. Kept separate from the publisher's write
/// protocol so the receiver can't save anything.
protocol ActiveSessionCloudReading: Sendable {
  /// Returns nil when the record doesn't exist yet. Throws
  /// `ActiveSessionCloudError.zoneMissing` when the iPhone hasn't created the zone.
  func fetchActiveSession() async throws -> CKRecord?
}

extension LiveActiveSessionCloudDatabase: ActiveSessionCloudReading {}

/// Fetch-decode-apply for the iPad, shared by every wake path: launch, foreground, KVS change,
/// silent push, and later a notification service extension. Serialized so overlapping triggers
/// can't interleave. Has no UIKit dependency so an extension can host it.
actor IPadSyncEngine {
  enum Trigger: String {
    case launch
    case foreground
    case kvsChange
    case push
    case notificationExtension
    case selectionChanged
    case backgroundRefresh
  }

  enum Result: Equatable {
    case applied(IPadSyncReceiver.Outcome)
    case noRecord
    case fetchFailed
  }

  private static let log = Logger(subsystem: "com.darebalogun.foqos", category: "IPadSync")

  private let reader: ActiveSessionCloudReading
  private let receiver: IPadSyncReceiver

  init(reader: ActiveSessionCloudReading, receiver: IPadSyncReceiver) {
    self.reader = reader
    self.receiver = receiver
  }

  /// `force` re-applies even an already-applied update, for example after new app picks.
  func sync(_ trigger: Trigger, force: Bool = false) async -> Result {
    let result: Result
    do {
      if let record = try await reader.fetchActiveSession() {
        if let value = try? ActiveSessionCloudRecord(record: record) {
          result = .applied(receiver.receive(value, force: force))
        } else {
          let hint = (record["profileId"] as? String).flatMap(UUID.init(uuidString:))
          result = .applied(receiver.receiveUndecodable(profileIdHint: hint))
        }
      } else {
        result = .noRecord
      }
    } catch ActiveSessionCloudError.zoneMissing {
      result = .noRecord
    } catch {
      Self.log.error("iPad sync fetch failed: \(String(describing: error), privacy: .public)")
      result = .fetchFailed
    }
    Self.log.info(
      "iPad sync trigger=\(trigger.rawValue, privacy: .public) result=\(String(describing: result), privacy: .public)"
    )
    return result
  }
}

extension IPadSyncEngine {
  /// Live composition for the iPad app and the notification extension: change-token CloudKit
  /// reader, ManagedSettings applier, and tokens plus receiver state in the app group so every
  /// host shares them.
  /// The iPad's live engine over its own app picks. Shared by the app and the notification
  /// service extension so both apply the same way.
  static func liveReceiver() -> IPadSyncEngine? {
    guard let selections = IPadProfileSelectionStore.shared else { return nil }
    return live(selection: { selections.selection(for: $0) })
  }

  static func live(
    selection: @escaping (UUID) -> FamilyActivitySelection?,
    unknownStatePolicy: IPadUnknownStatePolicy = .shieldLastProfile
  ) -> IPadSyncEngine? {
    guard let defaults = IPadSyncDefaults.shared else { return nil }
    let receiver = IPadSyncReceiver(
      applier: ManagedSettingsIPadShieldApplier(selection: selection),
      store: UserDefaultsIPadSyncReceiverStore(defaults: defaults),
      unknownStatePolicy: unknownStatePolicy)
    let reader = ActiveSessionChangeReader(
      fetcher: LiveActiveSessionChangeFetcher(),
      store: UserDefaultsActiveSessionChangeStore(defaults: defaults))
    return IPadSyncEngine(reader: reader, receiver: receiver)
  }
}
