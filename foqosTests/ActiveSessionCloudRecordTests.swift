import CloudKit
import XCTest

@testable import foqos

final class ActiveSessionCloudRecordTests: XCTestCase {
  private let profileId = UUID(uuidString: "52990B36-727A-40CA-9427-E26434984634")!
  private let updatedAt = Date(timeIntervalSinceReferenceDate: 786_000_000)

  // These must match the spike builds already installed on devices (spike/cloudkit-push).
  func testGivenSchemaConstants_WhenRead_ThenMatchTheCloudKitSpikeLayout() {
    XCTAssertEqual(ActiveSessionCloudRecord.recordType, "ActiveSession")
    XCTAssertEqual(ActiveSessionCloudRecord.zoneID.zoneName, "FoqosSync")
    XCTAssertEqual(ActiveSessionCloudRecord.recordID.recordName, "active")
    XCTAssertEqual(ActiveSessionCloudRecord.recordID.zoneID, ActiveSessionCloudRecord.zoneID)
    XCTAssertEqual(ActiveSessionCloudRecord.subscriptionID, "foqos-active-session")
    XCTAssertEqual(ActiveSessionCloudRecord.currentSchemaVersion, 1)
  }

  func testGivenActiveSession_WhenEncodedToCKRecord_ThenFieldsAreWritten() throws {
    let value = ActiveSessionCloudRecord(
      profileId: profileId, state: .active, sessionId: "session-1", updatedAt: updatedAt)
    let record = value.makeRecord()

    XCTAssertEqual(record.recordType, "ActiveSession")
    XCTAssertEqual(record.recordID, ActiveSessionCloudRecord.recordID)
    XCTAssertEqual(record["profileId"] as? String, profileId.uuidString)
    XCTAssertEqual(record["state"] as? String, "active")
    XCTAssertEqual(record["sessionId"] as? String, "session-1")
    XCTAssertEqual(record["updatedAt"] as? Date, updatedAt)
    XCTAssertEqual(record["schemaVersion"] as? Int, 1)
  }

  func testGivenEncodedRecord_WhenEncoded_ThenNoDomainsNamesOrTokensAreSynced() {
    let record = ActiveSessionCloudRecord(
      profileId: profileId, state: .active, sessionId: "s", updatedAt: updatedAt
    ).makeRecord()

    XCTAssertEqual(
      Set(record.allKeys()), ["profileId", "state", "sessionId", "updatedAt", "schemaVersion"])
    let sequenced = ActiveSessionCloudRecord(
      profileId: profileId, state: .active, sessionId: "s", updatedAt: updatedAt, sequence: 5
    ).makeRecord()
    XCTAssertEqual(
      Set(sequenced.allKeys()),
      ["profileId", "state", "sessionId", "updatedAt", "schemaVersion", "sequence"])
  }

  func testGivenWebRules_WhenEncoded_ThenPlainDomainsAndModeAreWritten() throws {
    let web = IPadWebRules(domains: ["example.com", "news.site"], mode: .allowOnly)
    let record = ActiveSessionCloudRecord(
      profileId: profileId, state: .active, sessionId: "s", updatedAt: updatedAt, web: web
    ).makeRecord()

    XCTAssertEqual(record["domains"] as? [String], ["example.com", "news.site"])
    XCTAssertEqual(record["domainMode"] as? String, "allowOnly")
    XCTAssertEqual(try ActiveSessionCloudRecord(record: record).web, web)
  }

  func testGivenRecordWithoutWebFields_WhenDecoded_ThenNoWebRules() throws {
    let record = ActiveSessionCloudRecord(
      profileId: profileId, state: .active, sessionId: "s", updatedAt: updatedAt
    ).makeRecord()

    XCTAssertEqual(try ActiveSessionCloudRecord(record: record).web, .none)
  }

  func testGivenUnknownDomainMode_WhenDecoded_ThenDomainsAreStillBlocked() throws {
    let record = ActiveSessionCloudRecord(
      profileId: profileId, state: .active, sessionId: "s", updatedAt: updatedAt
    ).makeRecord()
    record["domains"] = ["example.com"]
    record["domainMode"] = "somethingNew"

    XCTAssertEqual(
      try ActiveSessionCloudRecord(record: record).web,
      IPadWebRules(domains: ["example.com"], mode: .block))
  }

  func testGivenServerRecordWithDomains_WhenApplyingInactive_ThenWebFieldsAreCleared() {
    let server = ActiveSessionCloudRecord(
      profileId: profileId, state: .active, sessionId: "s", updatedAt: updatedAt,
      web: IPadWebRules(domains: ["example.com"], mode: .block)
    ).makeRecord()

    ActiveSessionCloudRecord(
      profileId: nil, state: .inactive, sessionId: nil, updatedAt: updatedAt
    ).apply(to: server)

    XCTAssertNil(server["domains"])
    XCTAssertNil(server["domainMode"])
  }

  func testGivenEveryState_WhenRoundTripped_ThenValueIsUnchanged() throws {
    let states: [ActiveProfileSyncRecord.State] = [.active, .breakActive, .inactive, .paused]
    for state in states {
      let value = ActiveSessionCloudRecord(
        profileId: profileId, state: state, sessionId: "s", updatedAt: updatedAt)
      XCTAssertEqual(try ActiveSessionCloudRecord(record: value.makeRecord()), value, "\(state)")
    }
  }

  func testGivenInactiveSessionWithoutProfile_WhenRoundTripped_ThenOptionalFieldsAreCleared()
    throws
  {
    let value = ActiveSessionCloudRecord(
      profileId: nil, state: .inactive, sessionId: nil, updatedAt: updatedAt)
    let record = value.makeRecord()

    XCTAssertNil(record["profileId"])
    XCTAssertNil(record["sessionId"])
    XCTAssertEqual(try ActiveSessionCloudRecord(record: record), value)
  }

  func testGivenExistingServerRecord_WhenApplyingInactive_ThenStaleProfileFieldsAreRemoved()
    throws
  {
    let server = ActiveSessionCloudRecord(
      profileId: profileId, state: .active, sessionId: "s", updatedAt: updatedAt
    ).makeRecord()

    ActiveSessionCloudRecord(
      profileId: nil, state: .inactive, sessionId: nil, updatedAt: updatedAt.addingTimeInterval(5)
    ).apply(to: server)

    XCTAssertNil(server["profileId"])
    XCTAssertNil(server["sessionId"])
    XCTAssertEqual(server["state"] as? String, "inactive")
    XCTAssertEqual(server["updatedAt"] as? Date, updatedAt.addingTimeInterval(5))
  }

  func testGivenRecordWithoutSchemaVersion_WhenDecoded_ThenVersionOneIsAssumed() throws {
    let record = CKRecord(
      recordType: ActiveSessionCloudRecord.recordType, recordID: ActiveSessionCloudRecord.recordID)
    record["state"] = "paused"
    record["updatedAt"] = updatedAt

    let value = try ActiveSessionCloudRecord(record: record)
    XCTAssertEqual(value.schemaVersion, 1)
    XCTAssertEqual(value.state, .paused)
  }

  func testGivenNewerSchemaWithExtraFields_WhenDecoded_ThenKnownFieldsAreRead() throws {
    let record = ActiveSessionCloudRecord(
      profileId: profileId, state: .active, sessionId: "s", updatedAt: updatedAt
    ).makeRecord()
    record["schemaVersion"] = 7
    record["somethingNew"] = "x"

    let value = try ActiveSessionCloudRecord(record: record)
    XCTAssertEqual(value.schemaVersion, 7)
    XCTAssertEqual(value.profileId, profileId)
    XCTAssertEqual(value.state, .active)
  }

  func testGivenWrongRecordType_WhenDecoded_ThenThrows() {
    let record = CKRecord(recordType: "Other", recordID: ActiveSessionCloudRecord.recordID)
    record["state"] = "active"
    record["updatedAt"] = updatedAt
    XCTAssertThrowsError(try ActiveSessionCloudRecord(record: record)) {
      XCTAssertEqual($0 as? ActiveSessionCloudRecord.DecodingError, .wrongRecordType("Other"))
    }
  }

  func testGivenMissingState_WhenDecoded_ThenThrows() {
    let record = CKRecord(
      recordType: ActiveSessionCloudRecord.recordType, recordID: ActiveSessionCloudRecord.recordID)
    record["updatedAt"] = updatedAt
    XCTAssertThrowsError(try ActiveSessionCloudRecord(record: record)) {
      XCTAssertEqual($0 as? ActiveSessionCloudRecord.DecodingError, .missingField("state"))
    }
  }

  func testGivenUnknownState_WhenDecoded_ThenThrows() {
    let record = CKRecord(
      recordType: ActiveSessionCloudRecord.recordType, recordID: ActiveSessionCloudRecord.recordID)
    record["state"] = "somethingNew"
    record["updatedAt"] = updatedAt
    XCTAssertThrowsError(try ActiveSessionCloudRecord(record: record)) {
      XCTAssertEqual(
        $0 as? ActiveSessionCloudRecord.DecodingError, .unknownState("somethingNew"))
    }
  }

  func testGivenMissingUpdatedAt_WhenDecoded_ThenThrows() {
    let record = CKRecord(
      recordType: ActiveSessionCloudRecord.recordType, recordID: ActiveSessionCloudRecord.recordID)
    record["state"] = "active"
    XCTAssertThrowsError(try ActiveSessionCloudRecord(record: record)) {
      XCTAssertEqual($0 as? ActiveSessionCloudRecord.DecodingError, .missingField("updatedAt"))
    }
  }

  func testGivenMalformedProfileId_WhenDecoded_ThenThrows() {
    let record = CKRecord(
      recordType: ActiveSessionCloudRecord.recordType, recordID: ActiveSessionCloudRecord.recordID)
    record["state"] = "active"
    record["updatedAt"] = updatedAt
    record["profileId"] = "not-a-uuid"
    XCTAssertThrowsError(try ActiveSessionCloudRecord(record: record)) {
      XCTAssertEqual(
        $0 as? ActiveSessionCloudRecord.DecodingError, .malformedProfileId("not-a-uuid"))
    }
  }

  func testGivenSchemaVersionFetchedAsInt64Number_WhenDecoded_ThenVersionIsRead() throws {
    let record = ActiveSessionCloudRecord(
      profileId: profileId, state: .active, sessionId: "s", updatedAt: updatedAt
    ).makeRecord()
    record["schemaVersion"] = NSNumber(value: Int64(3))

    XCTAssertEqual(try ActiveSessionCloudRecord(record: record).schemaVersion, 3)
  }

  func testGivenOlderServerRecord_WhenApplyingIfNewer_ThenServerIsUpdated() throws {
    let server = ActiveSessionCloudRecord(
      profileId: profileId, state: .active, sessionId: "s", updatedAt: updatedAt
    ).makeRecord()
    let newer = ActiveSessionCloudRecord(
      profileId: nil, state: .inactive, sessionId: nil, updatedAt: updatedAt.addingTimeInterval(1))

    XCTAssertTrue(newer.applyIfNewer(to: server))
    XCTAssertEqual(try ActiveSessionCloudRecord(record: server), newer)
  }

  func testGivenNewerServerRecord_WhenApplyingIfNewer_ThenServerIsLeftAlone() throws {
    let current = ActiveSessionCloudRecord(
      profileId: profileId, state: .active, sessionId: "s2", updatedAt: updatedAt)
    let server = current.makeRecord()
    let stale = ActiveSessionCloudRecord(
      profileId: nil, state: .inactive, sessionId: nil, updatedAt: updatedAt.addingTimeInterval(-1))

    XCTAssertFalse(stale.applyIfNewer(to: server))
    XCTAssertEqual(try ActiveSessionCloudRecord(record: server), current)
  }

  func testGivenUndecodableServerRecord_WhenApplyingIfNewer_ThenServerIsOverwritten() throws {
    let server = CKRecord(
      recordType: ActiveSessionCloudRecord.recordType, recordID: ActiveSessionCloudRecord.recordID)
    server["state"] = "somethingNew"
    let value = ActiveSessionCloudRecord(
      profileId: profileId, state: .active, sessionId: "s", updatedAt: updatedAt)

    XCTAssertTrue(value.applyIfNewer(to: server))
    XCTAssertEqual(try ActiveSessionCloudRecord(record: server), value)
  }

  func testGivenSequence_WhenRoundTripped_ThenSequenceIsKept() throws {
    let value = ActiveSessionCloudRecord(
      profileId: profileId, state: .active, sessionId: "s", updatedAt: updatedAt,
      sequence: 1_800_000_000_123)
    let record = value.makeRecord()

    XCTAssertEqual(record["sequence"] as? Int64, 1_800_000_000_123)
    XCTAssertEqual(try ActiveSessionCloudRecord(record: record), value)
  }

  func testGivenSpikeRecordWithoutSequence_WhenDecoded_ThenSequenceIsNil() throws {
    let record = ActiveSessionCloudRecord(
      profileId: profileId, state: .active, sessionId: "s", updatedAt: updatedAt
    ).makeRecord()
    XCTAssertNil(try ActiveSessionCloudRecord(record: record).sequence)
  }

  func testGivenServerWithHigherSequenceButOlderClock_WhenApplyingIfNewer_ThenServerIsLeftAlone()
    throws
  {
    let server = ActiveSessionCloudRecord(
      profileId: profileId, state: .active, sessionId: "s", updatedAt: updatedAt, sequence: 20
    ).makeRecord()
    let lowerSequence = ActiveSessionCloudRecord(
      profileId: nil, state: .inactive, sessionId: nil, updatedAt: updatedAt.addingTimeInterval(60),
      sequence: 19)

    XCTAssertFalse(lowerSequence.applyIfNewer(to: server))
  }

  func testGivenRecord_WhenAskedForMarker_ThenCarriesSequenceAndTimestamp() {
    let value = ActiveSessionCloudRecord(
      profileId: nil, state: .inactive, sessionId: nil, updatedAt: updatedAt, sequence: 3)
    XCTAssertEqual(value.marker, IPadSyncMarker(sequence: 3, updatedAt: updatedAt))
  }
}
