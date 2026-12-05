import Foundation
import XCTest

/// The shipped Mac app decodes `activeProfileSyncRecord`, so record changes for iPad sync must stay
/// additive. These tests pin the wire format. Additive fields are allowed: update the golden JSON
/// deliberately, and keep `ShippedMacV1Record` decoding it.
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
    for state in Self.allStates {
      let record = ActiveProfileSyncRecord(
        profileId: profileId, profileName: "Work", sessionId: "s", domains: ["a.com"],
        domainMode: .block, state: state, updatedAt: Date(timeIntervalSinceReferenceDate: 1)
      )
      let decoded = try JSONDecoder().decode(
        ActiveProfileSyncRecord.self, from: JSONEncoder().encode(record))
      XCTAssertEqual(decoded, record, "state \(state)")
    }
  }

  func testGivenRecord_WhenEncodedLikeThePublisher_ThenMatchesGoldenJSON() throws {
    let record = ActiveProfileSyncRecord(
      profileId: profileId, profileName: "Work", sessionId: "session-1", domains: ["example.com"],
      domainMode: .allowOnly, state: .paused,
      updatedAt: Date(timeIntervalSinceReferenceDate: 786_000_000.5)
    )
    // Same encoder configuration as ActiveProfileSyncStore.publish (default JSONEncoder).
    let encoder = JSONEncoder()
    encoder.outputFormatting = .sortedKeys
    let json = String(decoding: try encoder.encode(record), as: UTF8.self)

    XCTAssertEqual(
      json,
      #"{"domainMode":"allowOnly","domains":["example.com"],"#
        + #""profileId":"52990B36-727A-40CA-9427-E26434984634","profileName":"Work","#
        + #""sessionId":"session-1","state":"paused","updatedAt":786000000.5}"#)
    XCTAssertEqual(ActiveProfileSyncRecord.storeKey, "activeProfileSyncRecord")
  }

  func testGivenEveryStateFromCurrentPublisher_WhenDecodedByShippedMacDecoder_ThenFieldsMatch()
    throws
  {
    for state in Self.allStates {
      let record = ActiveProfileSyncRecord(
        profileId: profileId, profileName: "Work", sessionId: "s", domains: ["a.com"],
        domainMode: .allowOnly, state: state, updatedAt: Date(timeIntervalSinceReferenceDate: 1)
      )
      let shipped = try JSONDecoder().decode(
        ShippedMacV1Record.self, from: JSONEncoder().encode(record))

      XCTAssertEqual(shipped.profileId, profileId)
      XCTAssertEqual(shipped.profileName, "Work")
      XCTAssertEqual(shipped.sessionId, "s")
      XCTAssertEqual(shipped.domains, ["a.com"])
      XCTAssertEqual(shipped.domainMode, "allowOnly")
      XCTAssertEqual(shipped.state, state.rawValue)
      XCTAssertEqual(shipped.updatedAt, Date(timeIntervalSinceReferenceDate: 1))
    }
  }

  func testGivenUnknownState_WhenDecoded_ThenDecodingFails() {
    let json = #"{"state":"somethingNew","updatedAt":786000000}"#
    XCTAssertThrowsError(
      try JSONDecoder().decode(ActiveProfileSyncRecord.self, from: Data(json.utf8)))
  }

  /// Exhaustive on purpose: adding a state is a compile error here, forcing a decision about how
  /// shipped Macs (which throw on unknown states) will handle it.
  private static var allStates: [ActiveProfileSyncRecord.State] {
    let states: [ActiveProfileSyncRecord.State] = [.active, .breakActive, .inactive, .paused]
    for state in states {
      switch state {
      case .active, .breakActive, .inactive, .paused: break
      }
    }
    return states
  }
}

/// Frozen copy of the decoder in the Mac app shipped with sync v1 (FoqosShared @ 9810b16), with
/// enums as their known raw values. Do not update it to match new code.
private struct ShippedMacV1Record: Decodable {
  enum CodingKeys: String, CodingKey {
    case profileId, profileName, sessionId, domains, domainMode, state, updatedAt
  }

  static let knownDomainModes: Set<String> = ["allowOnly", "block"]
  static let knownStates: Set<String> = ["active", "breakActive", "inactive", "paused"]

  let profileId: UUID?
  let profileName: String?
  let sessionId: String?
  let domains: [String]
  let domainMode: String
  let state: String
  let updatedAt: Date

  init(from decoder: Decoder) throws {
    let container = try decoder.container(keyedBy: CodingKeys.self)
    profileId = try container.decodeIfPresent(UUID.self, forKey: .profileId)
    profileName = try container.decodeIfPresent(String.self, forKey: .profileName)
    sessionId = try container.decodeIfPresent(String.self, forKey: .sessionId)
    domains = try container.decodeIfPresent([String].self, forKey: .domains) ?? []
    let mode = try container.decodeIfPresent(String.self, forKey: .domainMode) ?? "block"
    guard Self.knownDomainModes.contains(mode) else {
      throw DecodingError.dataCorruptedError(
        forKey: .domainMode, in: container, debugDescription: "unknown domainMode")
    }
    domainMode = mode
    let rawState = try container.decode(String.self, forKey: .state)
    guard Self.knownStates.contains(rawState) else {
      throw DecodingError.dataCorruptedError(
        forKey: .state, in: container, debugDescription: "unknown state")
    }
    state = rawState
    updatedAt = try container.decode(Date.self, forKey: .updatedAt)
  }
}
