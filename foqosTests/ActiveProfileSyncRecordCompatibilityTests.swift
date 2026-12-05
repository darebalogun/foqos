import XCTest

@testable import foqos

/// The shipped Mac app decodes `activeProfileSyncRecord` with this same type, so record changes for
/// iPad sync must stay additive. These tests pin the wire format.
final class ActiveProfileSyncRecordCompatibilityTests: XCTestCase {
  private let profileId = UUID(uuidString: "52990B36-727A-40CA-9427-E26434984634")!

  func testGivenJSONFromShippedIPhoneApp_WhenDecoded_ThenAllFieldsRoundTrip() throws {
    let json = """
      {"profileId":"52990B36-727A-40CA-9427-E26434984634","profileName":"Work",\
      "sessionId":"session-1","domains":["example.com"],"domainMode":"allowOnly",\
      "state":"breakActive","updatedAt":786000000}
      """
    let record = try JSONDecoder().decode(ActiveProfileSyncRecord.self, from: Data(json.utf8))

    XCTAssertEqual(record.profileId, profileId)
    XCTAssertEqual(record.profileName, "Work")
    XCTAssertEqual(record.sessionId, "session-1")
    XCTAssertEqual(record.domains, ["example.com"])
    XCTAssertEqual(record.domainMode, .allowOnly)
    XCTAssertEqual(record.state, .breakActive)
    XCTAssertEqual(record.updatedAt, Date(timeIntervalSinceReferenceDate: 786_000_000))
  }

  func testGivenInactiveRecordWithOnlyRequiredFields_WhenDecoded_ThenDefaultsApply() throws {
    let json = #"{"state":"inactive","updatedAt":786000000}"#
    let record = try JSONDecoder().decode(ActiveProfileSyncRecord.self, from: Data(json.utf8))

    XCTAssertNil(record.profileId)
    XCTAssertNil(record.profileName)
    XCTAssertNil(record.sessionId)
    XCTAssertEqual(record.domains, [])
    XCTAssertEqual(record.domainMode, .block)
    XCTAssertEqual(record.state, .inactive)
  }

  func testGivenRecordWithFutureAdditiveFields_WhenDecoded_ThenUnknownKeysAreIgnored() throws {
    let json = """
      {"profileId":"52990B36-727A-40CA-9427-E26434984634","domains":[],"domainMode":"block",\
      "state":"active","updatedAt":786000000,"enableIPadSync":true,"schemaVersion":2}
      """
    let record = try JSONDecoder().decode(ActiveProfileSyncRecord.self, from: Data(json.utf8))

    XCTAssertEqual(record.profileId, profileId)
    XCTAssertEqual(record.state, .active)
  }

  func testGivenEveryState_WhenEncodedAndDecoded_ThenRecordIsUnchanged() throws {
    let states: [ActiveProfileSyncRecord.State] = [.active, .breakActive, .inactive, .paused]
    for state in states {
      let record = ActiveProfileSyncRecord(
        profileId: profileId, profileName: "Work", sessionId: "s", domains: ["a.com"],
        domainMode: .block, state: state, updatedAt: Date(timeIntervalSinceReferenceDate: 1)
      )
      let decoded = try JSONDecoder().decode(
        ActiveProfileSyncRecord.self, from: JSONEncoder().encode(record))
      XCTAssertEqual(decoded, record, "state \(state)")
    }
  }

  func testGivenRecord_WhenEncoded_ThenWireKeysAndStateNamesAreStable() throws {
    let record = ActiveProfileSyncRecord(
      profileId: profileId, profileName: "Work", sessionId: "s", domains: [],
      domainMode: .block, state: .paused, updatedAt: Date(timeIntervalSinceReferenceDate: 1)
    )
    let object = try XCTUnwrap(
      JSONSerialization.jsonObject(with: JSONEncoder().encode(record)) as? [String: Any])

    XCTAssertEqual(
      Set(object.keys),
      ["profileId", "profileName", "sessionId", "domains", "domainMode", "state", "updatedAt"])
    XCTAssertEqual(object["state"] as? String, "paused")
    XCTAssertEqual(object["domainMode"] as? String, "block")
    XCTAssertEqual(ActiveProfileSyncRecord.storeKey, "activeProfileSyncRecord")
  }

  func testGivenUnknownState_WhenDecoded_ThenDecodingFails() {
    let json = #"{"state":"somethingNew","updatedAt":786000000}"#
    XCTAssertThrowsError(
      try JSONDecoder().decode(ActiveProfileSyncRecord.self, from: Data(json.utf8)))
  }
}
