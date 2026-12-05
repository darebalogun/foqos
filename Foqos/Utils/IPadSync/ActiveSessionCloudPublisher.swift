import CloudKit
import Foundation
import OSLog
import UIKit

/// iPhone side of iPad sync: writes the `ActiveSession` record next to the KVS write so a
/// `CKDatabaseSubscription` can wake the iPad. Gated on profiles with iPad sync, never runs on the
/// iPad, and carries identity and state only.
enum ActiveSessionCloudPublisher {
  typealias SaveError = ActiveSessionCloudError

  enum Outcome: Equatable {
    case saved
    case skippedStale
  }

  static let containerIdentifier = ActiveSessionCloudError.containerIdentifier
  static let maxSaveAttempts = 3

  private static let log = Logger(
    subsystem: "com.darebalogun.foqos", category: "ActiveSessionCloudPublisher")

  // MARK: - Entry point

  /// Fire-and-forget publish for the app and the DeviceActivityMonitor extension. In an extension
  /// it blocks up to `extensionTimeout` so the save isn't cut off when the callback returns.
  static func publish(
    session: SharedData.SessionSnapshot?,
    profile: SharedData.ProfileSnapshot?,
    extensionTimeout: TimeInterval = 10
  ) {
    guard
      shouldPublish(
        isReceiverDevice: UIDevice.current.userInterfaceIdiom == .pad,
        profiles: Array(SharedData.profileSnapshots.values)),
      let defaults = IPadSyncDefaults.shared
    else { return }

    let value = record(
      session: session, profile: profile, sequence: ActiveSessionSequence.next(defaults: defaults),
      now: Date())
    let isExtension = Bundle.main.bundlePath.hasSuffix(".appex")
    let done = DispatchSemaphore(value: 0)
    Task.detached(priority: .userInitiated) {
      do {
        let outcome = try await save(value, to: LiveActiveSessionCloudDatabase())
        log.info(
          "ActiveSession \(String(describing: outcome), privacy: .public) state=\(value.state.rawValue, privacy: .public) seq=\(value.sequence ?? -1)"
        )
      } catch {
        log.error("ActiveSession save failed: \(String(describing: error), privacy: .public)")
      }
      done.signal()
    }
    if isExtension {
      _ = done.wait(timeout: .now() + extensionTimeout)
    }
  }

  // MARK: - Pure logic

  static func shouldPublish(isReceiverDevice: Bool, profiles: [SharedData.ProfileSnapshot]) -> Bool
  {
    guard !isReceiverDevice else { return false }
    return profiles.contains { $0.enableIPadSync == true }
  }

  static func record(
    session: SharedData.SessionSnapshot?,
    profile: SharedData.ProfileSnapshot?,
    sequence: Int64,
    now: Date,
    appSyncMode: IPadAppSyncMode = .current()
  ) -> ActiveSessionCloudRecord {
    if let session, session.endTime == nil,
      let profile, profile.id == session.blockedProfileId, profile.enableIPadSync == true
    {
      return ActiveSessionCloudRecord(
        profileId: profile.id,
        state: ActiveProfileSyncStore.state(for: session, profile: profile),
        sessionId: session.id,
        updatedAt: now,
        sequence: sequence,
        web: IPadWebRules(
          domains: FilterRules.normalize(profile.domains ?? []),
          mode: profile.enableAllowModeDomains ? .allowOnly : .block),
        apps: appSyncMode == .syncedSelection
          ? IPadSyncedApps(selectionData: try? JSONEncoder().encode(profile.selectedActivity))
          : .none
      )
    }
    return ActiveSessionCloudRecord(
      profileId: nil, state: .inactive, sessionId: nil, updatedAt: now, sequence: sequence)
  }

  /// Fetch-modify-save with retry on conflicts, never overwriting a newer server record.
  static func save(
    _ value: ActiveSessionCloudRecord,
    to database: ActiveSessionCloudDatabase
  ) async throws -> Outcome {
    var candidate: CKRecord
    do {
      if let server = try await database.fetchActiveSession() {
        guard value.applyIfNewer(to: server) else { return .skippedStale }
        candidate = server
      } else {
        candidate = value.makeRecord()
      }
    } catch SaveError.zoneMissing {
      try await database.createZone()
      candidate = value.makeRecord()
    }

    for _ in 0..<maxSaveAttempts {
      do {
        try await database.save(candidate)
        return .saved
      } catch SaveError.conflict(let server) {
        guard value.applyIfNewer(to: server) else { return .skippedStale }
        candidate = server
      } catch SaveError.zoneMissing {
        try await database.createZone()
        candidate = value.makeRecord()
      }
    }
    throw SaveError.gaveUp
  }

  static func classify(_ error: Error) -> SaveError? {
    ActiveSessionCloudError.classify(error)
  }

}
