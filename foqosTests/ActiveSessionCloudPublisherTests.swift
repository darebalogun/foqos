import CloudKit
import XCTest

@testable import foqos

final class ActiveSessionCloudPublisherTests: XCTestCase {
  private let t0 = Date(timeIntervalSince1970: 1_800_000_000)
  private let profileId = UUID(uuidString: "52990B36-727A-40CA-9427-E26434984634")!

  // MARK: - Record

  func testGivenOpenSessionForIPadSyncProfile_WhenBuildingRecord_ThenActiveWithIdentity() {
    // App picks are covered in IPadAppSyncTests; this checks identity and state only.
    let record = ActiveSessionCloudPublisher.record(
      session: session(), profile: profile(iPadSync: true), sequence: 7, now: t0,
      appSyncMode: .localPicks)

    XCTAssertEqual(
      record,
      ActiveSessionCloudRecord(
        profileId: profileId, state: .active, sessionId: "session-1", updatedAt: t0, sequence: 7))
  }

  func testGivenProfileWithWebsites_WhenBuildingRecord_ThenCarriesNormalizedDomainsAndMode() {
    let model = BlockedProfiles(
      id: profileId, name: "Work", enableAllowModeDomains: true, enableIPadSync: true,
      domains: ["Example.com.", " news.site", "example.com"])

    let record = ActiveSessionCloudPublisher.record(
      session: session(), profile: BlockedProfiles.getSnapshot(for: model), sequence: 7, now: t0)

    XCTAssertEqual(
      record.web, IPadWebRules(domains: ["example.com", "news.site"], mode: .allowOnly))
  }

  func testGivenNoSession_WhenBuildingRecord_ThenNoWebRules() {
    let record = ActiveSessionCloudPublisher.record(
      session: nil, profile: profile(iPadSync: true), sequence: 7, now: t0)

    XCTAssertEqual(record.web, .none)
  }

  func testGivenProfileWithoutIPadSync_WhenBuildingRecord_ThenInactiveEvenIfMacSyncIsOn() {
    let record = ActiveSessionCloudPublisher.record(
      session: session(), profile: profile(iPadSync: false, macSync: true), sequence: 7, now: t0)

    XCTAssertEqual(record, inactive(sequence: 7))
  }

  func testGivenEndedOrMissingSession_WhenBuildingRecord_ThenInactive() {
    XCTAssertEqual(
      ActiveSessionCloudPublisher.record(
        session: session(endTime: t0), profile: profile(iPadSync: true), sequence: 1, now: t0),
      inactive(sequence: 1))
    XCTAssertEqual(
      ActiveSessionCloudPublisher.record(session: nil, profile: nil, sequence: 2, now: t0),
      inactive(sequence: 2))
  }

  func testGivenProfileForADifferentSession_WhenBuildingRecord_ThenInactive() {
    var other = profile(iPadSync: true)
    other.id = UUID()
    XCTAssertEqual(
      ActiveSessionCloudPublisher.record(session: session(), profile: other, sequence: 1, now: t0),
      inactive(sequence: 1))
  }

  func testGivenPausedSession_WhenBuildingRecord_ThenPausedLikeTheKVSRecord() {
    let record = ActiveSessionCloudPublisher.record(
      session: session(pauseStartTime: t0), profile: profile(iPadSync: true), sequence: 1, now: t0)
    XCTAssertEqual(record.state, .paused)
  }

  // MARK: - Gate

  func testGivenIPad_WhenCheckingGate_ThenNeverPublishes() {
    XCTAssertFalse(
      ActiveSessionCloudPublisher.shouldPublish(
        isReceiverDevice: true, profiles: [profile(iPadSync: true)]))
  }

  func testGivenNoIPadSyncProfiles_WhenCheckingGate_ThenSkipsCloudKit() {
    XCTAssertFalse(
      ActiveSessionCloudPublisher.shouldPublish(
        isReceiverDevice: false, profiles: [profile(iPadSync: false, macSync: true)]))
  }

  func testGivenAnyIPadSyncProfile_WhenCheckingGate_ThenPublishes() {
    XCTAssertTrue(
      ActiveSessionCloudPublisher.shouldPublish(
        isReceiverDevice: false, profiles: [profile(iPadSync: false), profile(iPadSync: true)]))
  }

  // MARK: - Save

  func testGivenNoServerRecord_WhenSaving_ThenCreatesIt() async throws {
    let database = FakeCloudDatabase()
    let value = active(sequence: 1)

    let outcome = try await ActiveSessionCloudPublisher.save(value, to: database)

    XCTAssertEqual(outcome, .saved)
    XCTAssertEqual(try database.storedValue(), value)
  }

  func testGivenOlderServerRecord_WhenSaving_ThenUpdatesTheFetchedRecord() async throws {
    let database = FakeCloudDatabase(server: active(sequence: 1).makeRecord())

    let outcome = try await ActiveSessionCloudPublisher.save(inactive(sequence: 2), to: database)

    XCTAssertEqual(outcome, .saved)
    XCTAssertEqual(try database.storedValue(), inactive(sequence: 2))
    XCTAssertTrue(database.lastSavedWasFetchedInstance)
  }

  func testGivenNewerServerRecord_WhenSaving_ThenSkipsWithoutWriting() async throws {
    let database = FakeCloudDatabase(server: active(sequence: 5).makeRecord())

    let outcome = try await ActiveSessionCloudPublisher.save(inactive(sequence: 4), to: database)

    XCTAssertEqual(outcome, .skippedStale)
    XCTAssertEqual(database.saveCount, 0)
  }

  func testGivenConcurrentWriter_WhenSaveConflicts_ThenRetriesOnTheServerRecord() async throws {
    let database = FakeCloudDatabase(server: active(sequence: 1).makeRecord())
    database.conflictOnNextSave = active(sequence: 2).makeRecord()

    let outcome = try await ActiveSessionCloudPublisher.save(inactive(sequence: 3), to: database)

    XCTAssertEqual(outcome, .saved)
    XCTAssertEqual(database.saveCount, 2)
    XCTAssertEqual(try database.storedValue(), inactive(sequence: 3))
  }

  func testGivenConflictWithNewerServerRecord_WhenRetrying_ThenSkips() async throws {
    let database = FakeCloudDatabase(server: active(sequence: 1).makeRecord())
    database.conflictOnNextSave = active(sequence: 9).makeRecord()

    let outcome = try await ActiveSessionCloudPublisher.save(inactive(sequence: 3), to: database)

    XCTAssertEqual(outcome, .skippedStale)
  }

  func testGivenMissingZone_WhenSaving_ThenCreatesZoneAndSaves() async throws {
    let database = FakeCloudDatabase()
    database.zoneExists = false

    let outcome = try await ActiveSessionCloudPublisher.save(active(sequence: 1), to: database)

    XCTAssertEqual(outcome, .saved)
    XCTAssertTrue(database.zoneExists)
  }

  func testGivenEndlessConflicts_WhenSaving_ThenGivesUpWithAnError() async {
    let database = FakeCloudDatabase(server: active(sequence: 1).makeRecord())
    database.alwaysConflict = true

    do {
      _ = try await ActiveSessionCloudPublisher.save(inactive(sequence: 2), to: database)
      XCTFail("expected an error")
    } catch {
      XCTAssertEqual(database.saveCount, ActiveSessionCloudPublisher.maxSaveAttempts)
    }
  }

  // MARK: - CKError mapping

  func testGivenCKErrors_WhenClassified_ThenMapsConflictZoneAndMissing() {
    let server = active(sequence: 1).makeRecord()
    let conflict = CKError(
      .serverRecordChanged, userInfo: [CKRecordChangedErrorServerRecordKey: server])
    XCTAssertEqual(
      ActiveSessionCloudPublisher.classify(conflict), .conflict(server: server))
    XCTAssertEqual(ActiveSessionCloudPublisher.classify(CKError(.zoneNotFound)), .zoneMissing)
    XCTAssertEqual(ActiveSessionCloudPublisher.classify(CKError(.unknownItem)), .recordMissing)
    XCTAssertNil(ActiveSessionCloudPublisher.classify(CKError(.networkUnavailable)))
  }

  // MARK: - Helpers

  private func active(sequence: Int64) -> ActiveSessionCloudRecord {
    ActiveSessionCloudRecord(
      profileId: profileId, state: .active, sessionId: "session-1", updatedAt: t0,
      sequence: sequence)
  }

  private func inactive(sequence: Int64) -> ActiveSessionCloudRecord {
    ActiveSessionCloudRecord(
      profileId: nil, state: .inactive, sessionId: nil, updatedAt: t0, sequence: sequence)
  }

  private func session(endTime: Date? = nil, pauseStartTime: Date? = nil)
    -> SharedData.SessionSnapshot
  {
    SharedData.SessionSnapshot(
      id: "session-1", tag: "tag", blockedProfileId: profileId, startTime: t0, endTime: endTime,
      breakStartTime: nil, breakEndTime: nil, pauseStartTime: pauseStartTime, pauseEndTime: nil,
      forceStarted: false)
  }

  private func profile(iPadSync: Bool, macSync: Bool = false) -> SharedData.ProfileSnapshot {
    let model = BlockedProfiles(
      id: profileId, name: "Work", enableMacSync: macSync, enableIPadSync: iPadSync)
    return BlockedProfiles.getSnapshot(for: model)
  }
}

/// In-memory stand-in for the private database with CloudKit's save semantics.
private final class FakeCloudDatabase: ActiveSessionCloudDatabase, @unchecked Sendable {
  var server: CKRecord?
  var zoneExists = true
  var conflictOnNextSave: CKRecord?
  var alwaysConflict = false
  private(set) var saveCount = 0
  private(set) var lastSavedWasFetchedInstance = false
  private var fetched: CKRecord?

  init(server: CKRecord? = nil) { self.server = server }

  func fetchActiveSession() async throws -> CKRecord? {
    guard zoneExists else { throw ActiveSessionCloudPublisher.SaveError.zoneMissing }
    fetched = server.map { $0.copy() as! CKRecord }
    return fetched
  }

  func save(_ record: CKRecord) async throws {
    saveCount += 1
    guard zoneExists else { throw ActiveSessionCloudPublisher.SaveError.zoneMissing }
    if alwaysConflict, let server {
      throw ActiveSessionCloudPublisher.SaveError.conflict(server: server.copy() as! CKRecord)
    }
    if let conflict = conflictOnNextSave {
      conflictOnNextSave = nil
      server = conflict
      throw ActiveSessionCloudPublisher.SaveError.conflict(server: conflict.copy() as! CKRecord)
    }
    lastSavedWasFetchedInstance = record === fetched
    server = record
  }

  func createZone() async throws { zoneExists = true }

  func storedValue() throws -> ActiveSessionCloudRecord {
    try ActiveSessionCloudRecord(record: XCTUnwrap(server))
  }
}
