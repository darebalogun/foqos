import CloudKit
import XCTest

@testable import foqos

final class ActiveSessionChangeReaderTests: XCTestCase {
  private let zone = ActiveSessionCloudRecord.zoneID
  private let otherZone = CKRecordZone.ID(zoneName: "Other", ownerName: CKCurrentUserDefaultName)
  private let t0 = Date(timeIntervalSince1970: 1_800_000_000)

  private var fetcher: FakeChangeFetcher!
  private var store: MemoryChangeStore!
  private var reader: ActiveSessionChangeReader!

  override func setUp() {
    super.setUp()
    fetcher = FakeChangeFetcher()
    store = MemoryChangeStore()
    reader = ActiveSessionChangeReader(fetcher: fetcher, store: store)
  }

  private func activeRecord(seq: Int64) -> CKRecord {
    ActiveSessionCloudRecord(
      profileId: UUID(), state: .active, sessionId: "s", updatedAt: t0, sequence: seq
    ).makeRecord()
  }

  private func sequence(of record: CKRecord?) -> Int64? {
    (record?["sequence"] as? NSNumber)?.int64Value
  }

  func testGivenNoTokens_WhenFetching_ThenReadsZoneFromScratchAndSavesTokens() async throws {
    fetcher.databaseResults = [
      .success(.init(changedZoneIDs: [zone], deletedZoneIDs: [], token: d("db1")))
    ]
    fetcher.zoneResults = [
      .success(.init(changed: [activeRecord(seq: 1)], deletedIDs: [], token: d("z1")))
    ]

    let record = try await reader.fetchActiveSession()

    XCTAssertEqual(sequence(of: record), 1)
    XCTAssertEqual(fetcher.databaseTokensSeen, [nil])
    XCTAssertEqual(fetcher.zoneTokensSeen, [nil])
    XCTAssertEqual(store.databaseToken, d("db1"))
    XCTAssertEqual(store.zoneToken, d("z1"))
  }

  func testGivenFirstRunAndDatabaseListsNoZone_WhenFetching_ThenStillReadsTheZoneOnce() async throws
  {
    fetcher.databaseResults = [
      .success(.init(changedZoneIDs: [], deletedZoneIDs: [], token: d("db1")))
    ]
    fetcher.zoneResults = [
      .success(.init(changed: [activeRecord(seq: 1)], deletedIDs: [], token: d("z1")))
    ]

    let record = try await reader.fetchActiveSession()

    XCTAssertEqual(sequence(of: record), 1)
    XCTAssertEqual(fetcher.zoneTokensSeen, [nil])
  }

  func testGivenNothingChanged_WhenFetching_ThenSkipsZoneAndReturnsLastRecord() async throws {
    try await primeWith(seq: 1)
    fetcher.databaseResults = [
      .success(.init(changedZoneIDs: [], deletedZoneIDs: [], token: d("db2")))
    ]

    let record = try await reader.fetchActiveSession()

    XCTAssertEqual(sequence(of: record), 1)
    XCTAssertEqual(fetcher.databaseTokensSeen.last, d("db1"))
    XCTAssertEqual(fetcher.zoneTokensSeen, [nil])
    XCTAssertEqual(store.databaseToken, d("db2"))
  }

  func testGivenOnlyAnotherZoneChanged_WhenFetching_ThenSkipsOurZone() async throws {
    try await primeWith(seq: 1)
    fetcher.databaseResults = [
      .success(.init(changedZoneIDs: [otherZone], deletedZoneIDs: [], token: d("db2")))
    ]

    _ = try await reader.fetchActiveSession()

    XCTAssertEqual(fetcher.zoneTokensSeen, [nil])
  }

  func testGivenOurZoneChanged_WhenFetching_ThenReadsChangesSinceZoneToken() async throws {
    try await primeWith(seq: 1)
    fetcher.databaseResults = [
      .success(.init(changedZoneIDs: [zone], deletedZoneIDs: [], token: d("db2")))
    ]
    fetcher.zoneResults = [
      .success(.init(changed: [activeRecord(seq: 2)], deletedIDs: [], token: d("z2")))
    ]

    let record = try await reader.fetchActiveSession()

    XCTAssertEqual(sequence(of: record), 2)
    XCTAssertEqual(fetcher.zoneTokensSeen.last, d("z1"))
    XCTAssertEqual(store.zoneToken, d("z2"))
  }

  func testGivenRecordDeleted_WhenFetching_ThenReturnsNil() async throws {
    try await primeWith(seq: 1)
    fetcher.databaseResults = [
      .success(.init(changedZoneIDs: [zone], deletedZoneIDs: [], token: d("db2")))
    ]
    fetcher.zoneResults = [
      .success(.init(changed: [], deletedIDs: [ActiveSessionCloudRecord.recordID], token: d("z2")))
    ]

    let record = try await reader.fetchActiveSession()
    XCTAssertNil(record)
  }

  func testGivenZoneDeleted_WhenFetching_ThenForgetsZoneAndReturnsNil() async throws {
    try await primeWith(seq: 1)
    fetcher.databaseResults = [
      .success(.init(changedZoneIDs: [], deletedZoneIDs: [zone], token: d("db2")))
    ]

    let record = try await reader.fetchActiveSession()

    XCTAssertNil(record)
    XCTAssertNil(store.zoneToken)
    XCTAssertNil(store.cachedRecord)
    XCTAssertEqual(store.databaseToken, d("db2"))
  }

  func testGivenExpiredDatabaseToken_WhenFetching_ThenStartsOverFromNil() async throws {
    try await primeWith(seq: 1)
    fetcher.databaseResults = [
      .failure(CKError(.changeTokenExpired)),
      .success(.init(changedZoneIDs: [zone], deletedZoneIDs: [], token: d("db2"))),
    ]
    fetcher.zoneResults = [.success(.init(changed: [], deletedIDs: [], token: d("z2")))]

    let record = try await reader.fetchActiveSession()

    XCTAssertEqual(Array(fetcher.databaseTokensSeen.suffix(2)), [d("db1"), nil])
    XCTAssertEqual(sequence(of: record), 1)
  }

  func testGivenExpiredZoneToken_WhenFetching_ThenRereadsZoneFromNil() async throws {
    try await primeWith(seq: 1)
    fetcher.databaseResults = [
      .success(.init(changedZoneIDs: [zone], deletedZoneIDs: [], token: d("db2")))
    ]
    fetcher.zoneResults = [
      .failure(CKError(.changeTokenExpired)),
      .success(.init(changed: [activeRecord(seq: 3)], deletedIDs: [], token: d("z3"))),
    ]

    let record = try await reader.fetchActiveSession()

    XCTAssertEqual(Array(fetcher.zoneTokensSeen.suffix(2)), [d("z1"), nil])
    XCTAssertEqual(sequence(of: record), 3)
  }

  func testGivenZoneReadFails_WhenFetching_ThenDatabaseTokenIsNotAdvanced() async throws {
    try await primeWith(seq: 1)
    fetcher.databaseResults = [
      .success(.init(changedZoneIDs: [zone], deletedZoneIDs: [], token: d("db2")))
    ]
    fetcher.zoneResults = [.failure(CKError(.networkUnavailable))]

    do {
      _ = try await reader.fetchActiveSession()
      XCTFail("expected an error")
    } catch {}

    XCTAssertEqual(store.databaseToken, d("db1"))
    XCTAssertEqual(store.zoneToken, d("z1"))
  }

  func testGivenZoneNotCreatedYet_WhenFetching_ThenZoneMissingAndDatabaseTokenSaved() async throws {
    fetcher.databaseResults = [
      .success(.init(changedZoneIDs: [], deletedZoneIDs: [], token: d("db1")))
    ]
    fetcher.zoneResults = [.failure(CKError(.zoneNotFound))]

    do {
      _ = try await reader.fetchActiveSession()
      XCTFail("expected zoneMissing")
    } catch let error as ActiveSessionCloudError {
      XCTAssertEqual(error, .zoneMissing)
    }
    XCTAssertEqual(store.databaseToken, d("db1"))
    XCTAssertNil(store.zoneToken)
  }

  func testGivenUserDefaultsStore_WhenWritten_ThenValuesRoundTrip() {
    let suite = "ActiveSessionChangeReaderTests"
    UserDefaults().removePersistentDomain(forName: suite)
    let defaults = UserDefaults(suiteName: suite)!
    var store = UserDefaultsActiveSessionChangeStore(defaults: defaults)

    store.databaseToken = d("db")
    store.zoneToken = d("z")
    store.cachedRecord = d("r")
    let reloaded = UserDefaultsActiveSessionChangeStore(defaults: defaults)

    XCTAssertEqual(reloaded.databaseToken, d("db"))
    XCTAssertEqual(reloaded.zoneToken, d("z"))
    XCTAssertEqual(reloaded.cachedRecord, d("r"))
    UserDefaults().removePersistentDomain(forName: suite)
  }

  // MARK: - Helpers

  private func d(_ string: String) -> Data { Data(string.utf8) }

  private func primeWith(seq: Int64) async throws {
    fetcher.databaseResults = [
      .success(.init(changedZoneIDs: [zone], deletedZoneIDs: [], token: d("db1")))
    ]
    fetcher.zoneResults = [
      .success(.init(changed: [activeRecord(seq: seq)], deletedIDs: [], token: d("z1")))
    ]
    _ = try await reader.fetchActiveSession()
  }
}

private final class FakeChangeFetcher: ActiveSessionChangeFetching, @unchecked Sendable {
  var databaseResults: [Result<ActiveSessionDatabaseChanges, Error>] = []
  var zoneResults: [Result<ActiveSessionZoneChanges, Error>] = []
  var databaseTokensSeen: [Data?] = []
  var zoneTokensSeen: [Data?] = []

  func databaseChanges(since token: Data?) async throws -> ActiveSessionDatabaseChanges {
    databaseTokensSeen.append(token)
    return try databaseResults.removeFirst().get()
  }

  func zoneChanges(in zoneID: CKRecordZone.ID, since token: Data?) async throws
    -> ActiveSessionZoneChanges
  {
    zoneTokensSeen.append(token)
    return try zoneResults.removeFirst().get()
  }
}

private final class MemoryChangeStore: ActiveSessionChangeStore, @unchecked Sendable {
  var databaseToken: Data?
  var zoneToken: Data?
  var cachedRecord: Data?
}
