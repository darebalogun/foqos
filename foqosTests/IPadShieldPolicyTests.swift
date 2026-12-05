import XCTest

@testable import foqos

final class IPadShieldPolicyTests: XCTestCase {
  private let profileId = UUID(uuidString: "52990B36-727A-40CA-9427-E26434984634")!
  private let t0 = Date(timeIntervalSinceReferenceDate: 786_000_000)

  func testGivenActiveStateWithProfile_ThenShieldsThatProfile() {
    XCTAssertEqual(
      IPadShieldPolicy.action(for: .active, profileId: profileId), .shield(profileId: profileId))
  }

  func testGivenBreakPausedOrInactive_ThenLifts() {
    for state: ActiveProfileSyncRecord.State in [.breakActive, .paused, .inactive] {
      XCTAssertEqual(IPadShieldPolicy.action(for: state, profileId: profileId), .lift, "\(state)")
      XCTAssertEqual(IPadShieldPolicy.action(for: state, profileId: nil), .lift, "\(state)")
    }
  }

  func testGivenActiveStateWithoutProfile_ThenLiftsBecauseThereIsNothingToShield() {
    XCTAssertEqual(IPadShieldPolicy.action(for: .active, profileId: nil), .lift)
  }

  func testGivenCloudRecord_ThenMapsItsStateAndProfile() {
    let record = ActiveSessionCloudRecord(
      profileId: profileId, state: .active, sessionId: "s", updatedAt: t0)
    XCTAssertEqual(IPadShieldPolicy.action(for: record), .shield(profileId: profileId))
  }

  func testGivenKVSSyncRecord_ThenMapsItsStateAndProfile() {
    let record = ActiveProfileSyncRecord(
      profileId: profileId, profileName: nil, sessionId: nil, domains: [], domainMode: .block,
      state: .paused, updatedAt: t0)
    XCTAssertEqual(IPadShieldPolicy.action(for: record), .lift)
  }

  func testGivenNothingAppliedYet_ThenAnyUpdateApplies() {
    XCTAssertTrue(IPadShieldPolicy.shouldApply(updatedAt: t0, lastAppliedAt: nil))
  }

  func testGivenNewerUpdate_ThenApplies() {
    XCTAssertTrue(
      IPadShieldPolicy.shouldApply(updatedAt: t0.addingTimeInterval(1), lastAppliedAt: t0))
  }

  func testGivenSameUpdateDeliveredByKVSAndCloudKit_ThenSecondCopyIsSkipped() {
    XCTAssertFalse(IPadShieldPolicy.shouldApply(updatedAt: t0, lastAppliedAt: t0))
  }

  func testGivenOutOfOrderOlderUpdate_ThenSkipped() {
    XCTAssertFalse(
      IPadShieldPolicy.shouldApply(updatedAt: t0.addingTimeInterval(-1), lastAppliedAt: t0))
  }
}
