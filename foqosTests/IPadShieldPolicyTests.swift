import XCTest

@testable import foqos

final class IPadShieldPolicyTests: XCTestCase {
  private let profileId = UUID(uuidString: "52990B36-727A-40CA-9427-E26434984634")!
  private let t0 = Date(timeIntervalSinceReferenceDate: 786_000_000)

  func testGivenActiveStateWithProfile_WhenMapped_ThenShieldsThatProfile() {
    XCTAssertEqual(
      IPadShieldPolicy.action(for: .active, profileId: profileId), .shield(profileId: profileId))
  }

  func testGivenBreakPausedOrInactive_WhenMapped_ThenLifts() {
    for state: ActiveProfileSyncRecord.State in [.breakActive, .paused, .inactive] {
      XCTAssertEqual(IPadShieldPolicy.action(for: state, profileId: profileId), .lift, "\(state)")
      XCTAssertEqual(IPadShieldPolicy.action(for: state, profileId: nil), .lift, "\(state)")
    }
  }

  func testGivenActiveStateWithoutProfile_WhenMapped_ThenLiftsBecauseThereIsNothingToShield() {
    XCTAssertEqual(IPadShieldPolicy.action(for: .active, profileId: nil), .lift)
  }

  func testGivenCloudRecord_WhenMapped_ThenUsesItsStateAndProfile() {
    let record = ActiveSessionCloudRecord(
      profileId: profileId, state: .active, sessionId: "s", updatedAt: t0)
    XCTAssertEqual(IPadShieldPolicy.action(for: record), .shield(profileId: profileId))
  }

  func testGivenKVSSyncRecord_WhenMapped_ThenUsesItsStateAndProfile() {
    let record = ActiveProfileSyncRecord(
      profileId: profileId, profileName: nil, sessionId: nil, domains: [], domainMode: .block,
      state: .paused, updatedAt: t0)
    XCTAssertEqual(IPadShieldPolicy.action(for: record), .lift)
  }

  func testGivenNothingAppliedYet_WhenUpdateArrives_ThenApplies() {
    XCTAssertTrue(IPadShieldPolicy.shouldApply(updatedAt: t0, lastAppliedAt: nil, now: t0))
  }

  func testGivenNewerUpdate_WhenChecked_ThenApplies() {
    XCTAssertTrue(
      IPadShieldPolicy.shouldApply(updatedAt: t0.addingTimeInterval(1), lastAppliedAt: t0, now: t0))
  }

  func testGivenSameUpdateDeliveredByKVSAndCloudKit_WhenSecondCopyArrives_ThenSkipped() {
    XCTAssertFalse(IPadShieldPolicy.shouldApply(updatedAt: t0, lastAppliedAt: t0, now: t0))
  }

  func testGivenOutOfOrderOlderUpdate_WhenChecked_ThenSkipped() {
    XCTAssertFalse(
      IPadShieldPolicy.shouldApply(updatedAt: t0.addingTimeInterval(-1), lastAppliedAt: t0, now: t0)
    )
  }

  func testGivenCloudKitMillisecondCopyOfKVSUpdate_WhenSecondCopyArrives_ThenSkipped() {
    let kvs = Date(timeIntervalSinceReferenceDate: 786_000_000.123_456)
    let cloudKit = Date(
      timeIntervalSince1970: (kvs.timeIntervalSince1970 * 1000).rounded(.down) / 1000)

    XCTAssertFalse(IPadShieldPolicy.shouldApply(updatedAt: kvs, lastAppliedAt: cloudKit, now: kvs))
    XCTAssertFalse(IPadShieldPolicy.shouldApply(updatedAt: cloudKit, lastAppliedAt: kvs, now: kvs))
  }

  func testGivenLastAppliedFarInTheFuture_WhenOlderUpdateArrives_ThenAppliesToRecoverFromClockSkew()
  {
    let futureApplied = t0.addingTimeInterval(3600)
    XCTAssertTrue(
      IPadShieldPolicy.shouldApply(updatedAt: t0, lastAppliedAt: futureApplied, now: t0))
  }

  func testGivenLastAppliedSlightlyAhead_WhenOlderUpdateArrives_ThenStillSkipped() {
    let slightlyAhead = t0.addingTimeInterval(60)
    XCTAssertFalse(
      IPadShieldPolicy.shouldApply(
        updatedAt: t0.addingTimeInterval(-1), lastAppliedAt: slightlyAhead, now: t0))
  }

  func testGivenBothSequenced_WhenHigherSequenceHasOlderClock_ThenSequenceWins() {
    let last = IPadSyncMarker(sequence: 10, updatedAt: t0)
    XCTAssertTrue(
      IPadShieldPolicy.shouldApply(
        IPadSyncMarker(sequence: 11, updatedAt: t0.addingTimeInterval(-600)), after: last, now: t0))
  }

  func testGivenBothSequenced_WhenSameOrLowerSequence_ThenSkipped() {
    let last = IPadSyncMarker(sequence: 10, updatedAt: t0)
    for sequence: Int64 in [9, 10] {
      XCTAssertFalse(
        IPadShieldPolicy.shouldApply(
          IPadSyncMarker(sequence: sequence, updatedAt: t0.addingTimeInterval(60)), after: last,
          now: t0),
        "\(sequence)")
    }
  }

  func testGivenUnsequencedUpdate_WhenComparedWithSequencedLast_ThenFallsBackToTimestamps() {
    let last = IPadSyncMarker(sequence: 10, updatedAt: t0)
    XCTAssertTrue(
      IPadShieldPolicy.shouldApply(
        IPadSyncMarker(sequence: nil, updatedAt: t0.addingTimeInterval(1)), after: last, now: t0))
    XCTAssertFalse(
      IPadShieldPolicy.shouldApply(
        IPadSyncMarker(sequence: nil, updatedAt: t0), after: last, now: t0))
  }

  func testGivenNoLastMarker_WhenChecked_ThenApplies() {
    XCTAssertTrue(
      IPadShieldPolicy.shouldApply(IPadSyncMarker(sequence: 1, updatedAt: t0), after: nil, now: t0))
  }
}
