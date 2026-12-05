import CloudKit
import Foundation

struct ActiveSessionDatabaseChanges {
  let changedZoneIDs: [CKRecordZone.ID]
  let deletedZoneIDs: [CKRecordZone.ID]
  /// Archived `CKServerChangeToken`.
  let token: Data?
}

struct ActiveSessionZoneChanges {
  let changed: [CKRecord]
  let deletedIDs: [CKRecord.ID]
  /// Archived `CKServerChangeToken`.
  let token: Data?
}

/// The two CloudKit change fetches, with server change tokens passed as archived data so the
/// reader can be tested without CloudKit. Implementations follow `moreComing` to the end.
protocol ActiveSessionChangeFetching: Sendable {
  func databaseChanges(since token: Data?) async throws -> ActiveSessionDatabaseChanges
  func zoneChanges(in zoneID: CKRecordZone.ID, since token: Data?) async throws
    -> ActiveSessionZoneChanges
}

/// Where the reader keeps its server change tokens and the last record it saw. Lives in the app
/// group so the app and the notification extension share one position in the change stream.
protocol ActiveSessionChangeStore {
  var databaseToken: Data? { get set }
  var zoneToken: Data? { get set }
  var cachedRecord: Data? { get set }
}

/// The iPad's CloudKit reader. It consumes database and zone changes with saved server change
/// tokens, as CloudKit expects from a `CKDatabaseSubscription` client: device trials showed that
/// reading the record directly let CloudKit throttle further pushes. Returns the current
/// ActiveSession record (from the last change when nothing changed), so the engine's behaviour is
/// the same as with a direct read.
///
/// Calls are serialized by `IPadSyncEngine` within a process. The app and the extension can race
/// across processes; at worst one re-reads changes it has already seen, which the receiver ignores.
final class ActiveSessionChangeReader: ActiveSessionCloudReading, @unchecked Sendable {
  private let fetcher: ActiveSessionChangeFetching
  private var store: ActiveSessionChangeStore
  private let zoneID = ActiveSessionCloudRecord.zoneID

  init(fetcher: ActiveSessionChangeFetching, store: ActiveSessionChangeStore) {
    self.fetcher = fetcher
    self.store = store
  }

  func fetchActiveSession() async throws -> CKRecord? {
    let database = try await withExpiredTokenRetry(
      { try await fetcher.databaseChanges(since: store.databaseToken) },
      reset: { store.databaseToken = nil })

    if database.deletedZoneIDs.contains(zoneID) {
      forgetZone()
    } else if database.changedZoneIDs.contains(zoneID) || store.zoneToken == nil {
      do {
        let zone = try await withExpiredTokenRetry(
          { try await fetcher.zoneChanges(in: zoneID, since: store.zoneToken) },
          reset: { store.zoneToken = nil })
        apply(zone)
      } catch  where ActiveSessionCloudError.classify(error) == .zoneMissing {
        forgetZone()
        store.databaseToken = database.token
        throw ActiveSessionCloudError.zoneMissing
      }
    }
    // Only advance past these database changes once the zone has been read.
    store.databaseToken = database.token
    return store.cachedRecord.flatMap(Self.decodeRecord)
  }

  private func apply(_ zone: ActiveSessionZoneChanges) {
    if zone.deletedIDs.contains(ActiveSessionCloudRecord.recordID) {
      store.cachedRecord = nil
    }
    if let record = zone.changed.last(where: { $0.recordID == ActiveSessionCloudRecord.recordID }) {
      store.cachedRecord = Self.encodeRecord(record)
    }
    store.zoneToken = zone.token
  }

  private func forgetZone() {
    store.zoneToken = nil
    store.cachedRecord = nil
  }

  private func withExpiredTokenRetry<T>(
    _ fetch: () async throws -> T, reset: () -> Void
  ) async throws -> T {
    do {
      return try await fetch()
    } catch let error as CKError where error.code == .changeTokenExpired {
      reset()
      return try await fetch()
    }
  }

  static func encodeRecord(_ record: CKRecord) -> Data? {
    try? NSKeyedArchiver.archivedData(withRootObject: record, requiringSecureCoding: true)
  }

  static func decodeRecord(_ data: Data) -> CKRecord? {
    try? NSKeyedUnarchiver.unarchivedObject(ofClass: CKRecord.self, from: data)
  }
}

struct UserDefaultsActiveSessionChangeStore: ActiveSessionChangeStore {
  static let databaseTokenKey = "ipadSync.changes.databaseToken"
  static let zoneTokenKey = "ipadSync.changes.zoneToken"
  static let cachedRecordKey = "ipadSync.changes.activeSessionRecord"

  let defaults: UserDefaults

  var databaseToken: Data? {
    get { defaults.data(forKey: Self.databaseTokenKey) }
    nonmutating set { defaults.set(newValue, forKey: Self.databaseTokenKey) }
  }

  var zoneToken: Data? {
    get { defaults.data(forKey: Self.zoneTokenKey) }
    nonmutating set { defaults.set(newValue, forKey: Self.zoneTokenKey) }
  }

  var cachedRecord: Data? {
    get { defaults.data(forKey: Self.cachedRecordKey) }
    nonmutating set { defaults.set(newValue, forKey: Self.cachedRecordKey) }
  }
}

/// CloudKit side of `ActiveSessionChangeFetching`, over the private database.
struct LiveActiveSessionChangeFetcher: ActiveSessionChangeFetching {
  private var database: CKDatabase {
    CKContainer(identifier: ActiveSessionCloudError.containerIdentifier).privateCloudDatabase
  }

  func databaseChanges(since token: Data?) async throws -> ActiveSessionDatabaseChanges {
    var current = token.flatMap(Self.decodeToken)
    var changed: [CKRecordZone.ID] = []
    var deleted: [CKRecordZone.ID] = []
    while true {
      let page = try await database.databaseChanges(since: current)
      changed += page.modifications.map(\.zoneID)
      deleted += page.deletions.map(\.zoneID)
      current = page.changeToken
      if !page.moreComing { break }
    }
    return ActiveSessionDatabaseChanges(
      changedZoneIDs: changed, deletedZoneIDs: deleted, token: current.flatMap(Self.encodeToken))
  }

  func zoneChanges(in zoneID: CKRecordZone.ID, since token: Data?) async throws
    -> ActiveSessionZoneChanges
  {
    var current = token.flatMap(Self.decodeToken)
    var changed: [CKRecord] = []
    var deleted: [CKRecord.ID] = []
    while true {
      let page = try await database.recordZoneChanges(inZoneWith: zoneID, since: current)
      for (_, result) in page.modificationResultsByID {
        if case .success(let modification) = result { changed.append(modification.record) }
      }
      deleted += page.deletions.map(\.recordID)
      current = page.changeToken
      if !page.moreComing { break }
    }
    return ActiveSessionZoneChanges(
      changed: changed, deletedIDs: deleted, token: current.flatMap(Self.encodeToken))
  }

  private static func encodeToken(_ token: CKServerChangeToken) -> Data? {
    try? NSKeyedArchiver.archivedData(withRootObject: token, requiringSecureCoding: true)
  }

  private static func decodeToken(_ data: Data) -> CKServerChangeToken? {
    try? NSKeyedUnarchiver.unarchivedObject(ofClass: CKServerChangeToken.self, from: data)
  }
}
