import CloudKit
import FamilyControls
import Foundation
import OSLog

/// Read side of the private database, used by the iPad. Kept separate from the publisher's write
/// protocol so the receiver can't save anything.
protocol ActiveSessionCloudReading: Sendable {
  /// Returns nil when the record doesn't exist yet. Throws
  /// `ActiveSessionCloudPublisher.SaveError.zoneMissing` when the iPhone hasn't created the zone.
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
          result = .applied(receiver.receiveUndecodable())
        }
      } else {
        result = .noRecord
      }
    } catch ActiveSessionCloudPublisher.SaveError.zoneMissing {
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
  /// Live composition for the iPad app (and later an NSE): CloudKit reader, ManagedSettings
  /// applier and receiver state in the app group so every host shares it.
  static func live(
    selection: @escaping (UUID) -> FamilyActivitySelection?,
    unknownStatePolicy: IPadUnknownStatePolicy = .keepCurrent
  ) -> IPadSyncEngine? {
    guard let defaults = ActiveSessionSequence.sharedDefaults else { return nil }
    let receiver = IPadSyncReceiver(
      applier: ManagedSettingsIPadShieldApplier(selection: selection),
      store: UserDefaultsIPadSyncReceiverStore(defaults: defaults),
      unknownStatePolicy: unknownStatePolicy)
    return IPadSyncEngine(reader: LiveActiveSessionCloudDatabase(), receiver: receiver)
  }
}
