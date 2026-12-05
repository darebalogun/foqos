import Foundation
import XCTest

final class AppBlockPolicyTests: XCTestCase {
  private let profileId = UUID()
  private let otherProfileId = UUID()

  private func record(
    _ state: ActiveProfileSyncRecord.State, profileId: UUID? = nil
  ) -> ActiveProfileSyncRecord {
    ActiveProfileSyncRecord(
      profileId: profileId ?? self.profileId, profileName: "Work", sessionId: "s1",
      domains: [], domainMode: .block, state: state, updatedAt: Date()
    )
  }

  private var lists: AppBlockLists {
    var lists = AppBlockLists()
    lists.setApps(
      [
        BlockedApp(bundleId: "com.tinyspeck.slackmacgap", name: "Slack"),
        BlockedApp(bundleId: "com.apple.Safari", name: "Safari"),
      ], for: profileId, profileName: "Work")
    lists.setApps(
      [BlockedApp(bundleId: "com.valvesoftware.steam", name: "Steam")], for: otherProfileId,
      profileName: "Gaming")
    return lists
  }

  func testGivenActiveRecord_WhenResolved_ThenOnlyThatProfilesAppsAreBlocked() {
    let blocked = AppBlockPolicy.blockedBundleIds(record: record(.active), lists: lists)
    XCTAssertEqual(blocked, ["com.tinyspeck.slackmacgap", "com.apple.safari"])
  }

  func testGivenNonActiveStates_WhenResolved_ThenNothingIsBlocked() {
    for state in [ActiveProfileSyncRecord.State.breakActive, .paused, .inactive] {
      XCTAssertEqual(
        AppBlockPolicy.blockedBundleIds(record: record(state), lists: lists), [],
        "state \(state.rawValue)")
    }
  }

  func testGivenNoRecord_WhenResolved_ThenNothingIsBlocked() {
    XCTAssertEqual(AppBlockPolicy.blockedBundleIds(record: nil, lists: lists), [])
  }

  func testGivenActiveRecordWithoutProfileId_WhenResolved_ThenNothingIsBlocked() {
    let record = ActiveProfileSyncRecord(
      profileId: nil, profileName: nil, sessionId: nil, domains: [], domainMode: .block,
      state: .active, updatedAt: Date())
    XCTAssertEqual(AppBlockPolicy.blockedBundleIds(record: record, lists: lists), [])
  }

  func testGivenUnknownProfile_WhenResolved_ThenNothingIsBlocked() {
    XCTAssertEqual(
      AppBlockPolicy.blockedBundleIds(record: record(.active, profileId: UUID()), lists: lists), [])
  }

  func testGivenAllowModeRecord_WhenResolved_ThenAppsAreStillBlocked() {
    let record = ActiveProfileSyncRecord(
      profileId: profileId, profileName: "Work", sessionId: "s1", domains: ["a.com"],
      domainMode: .allowOnly, state: .active, updatedAt: Date())
    XCTAssertEqual(AppBlockPolicy.blockedBundleIds(record: record, lists: lists).count, 2)
  }

  func testGivenProtectedAppsInList_WhenResolved_ThenTheyAreNeverBlocked() {
    var lists = AppBlockLists()
    lists.setApps(
      [
        BlockedApp(bundleId: "com.apple.finder", name: "Finder"),
        BlockedApp(bundleId: "com.apple.systempreferences", name: "System Settings"),
        BlockedApp(bundleId: "com.apple.dock", name: "Dock"),
        BlockedApp(bundleId: "com.apple.loginwindow", name: "loginwindow"),
        BlockedApp(bundleId: "com.darebalogun.foqos.mac", name: "Foqos"),
        BlockedApp(bundleId: "com.example.game", name: "Game"),
      ], for: profileId, profileName: "Work")
    let blocked = AppBlockPolicy.blockedBundleIds(
      record: record(.active), lists: lists, ownBundleId: "com.darebalogun.foqos.mac")
    XCTAssertEqual(blocked, ["com.example.game"])
  }

  func testGivenBlockedSet_WhenCheckingRunningApp_ThenMatchIsCaseInsensitive() {
    let blocked: Set<String> = ["com.tinyspeck.slackmacgap"]
    XCTAssertTrue(AppBlockPolicy.shouldBlock(bundleId: "com.tinyspeck.SlackMacGap", in: blocked))
    XCTAssertFalse(AppBlockPolicy.shouldBlock(bundleId: "com.apple.Notes", in: blocked))
    XCTAssertFalse(AppBlockPolicy.shouldBlock(bundleId: nil, in: blocked))
  }

  func testGivenSeenProfile_WhenRemembered_ThenItIsListedWithNoAppsAndNameUpdates() {
    var lists = AppBlockLists()
    lists.rememberProfile(id: profileId, name: "Work")
    XCTAssertEqual(lists.profiles.map(\.profileName), ["Work"])
    XCTAssertEqual(lists.apps(for: profileId), [])

    lists.setApps([BlockedApp(bundleId: "com.example.a", name: "A")], for: profileId)
    lists.rememberProfile(id: profileId, name: "Deep Work")
    XCTAssertEqual(lists.profiles.map(\.profileName), ["Deep Work"])
    XCTAssertEqual(lists.apps(for: profileId).map(\.bundleId), ["com.example.a"])
  }

  func testGivenDuplicateApps_WhenSet_ThenTheyAreDedupedAndSortedByName() {
    var lists = AppBlockLists()
    lists.setApps(
      [
        BlockedApp(bundleId: "com.example.zed", name: "Zed"),
        BlockedApp(bundleId: "com.example.ARC", name: "Arc"),
        BlockedApp(bundleId: "com.example.arc", name: "Arc"),
      ], for: profileId, profileName: "Work")
    XCTAssertEqual(lists.apps(for: profileId).map(\.name), ["Arc", "Zed"])
  }

  func testGivenLists_WhenRoundTripped_ThenTheyDecodeEqual() throws {
    let data = try JSONEncoder().encode(lists)
    let decoded = try JSONDecoder().decode(AppBlockLists.self, from: data)
    XCTAssertEqual(decoded, lists)
  }

  func testGivenCorruptData_WhenLoaded_ThenEmptyListsAreReturned() {
    XCTAssertEqual(AppBlockLists.decode(Data("nope".utf8)), AppBlockLists())
    XCTAssertEqual(AppBlockLists.decode(nil), AppBlockLists())
  }
}
