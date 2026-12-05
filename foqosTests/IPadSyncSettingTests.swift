import XCTest

@testable import foqos

final class IPadSyncSettingTests: ModelRegressionTestCase {
  func testGivenNewProfile_WhenCreated_ThenIPadSyncIsOff() {
    XCTAssertFalse(BlockedProfiles(name: "New").enableIPadSync)
  }

  func testGivenProfile_WhenIPadSyncEnabled_ThenPersistedAndInSnapshot() throws {
    let profile = BlockedProfiles(name: "iPad")
    context.insert(profile)

    _ = try BlockedProfiles.updateProfile(profile, in: context, enableIPadSync: true)

    let fetched = try XCTUnwrap(BlockedProfiles.findProfile(byID: profile.id, in: freshContext()))
    XCTAssertTrue(fetched.enableIPadSync)
    XCTAssertEqual(SharedData.snapshot(for: profile.id.uuidString)?.enableIPadSync, true)
  }

  func testGivenIPadSyncOnly_WhenUpdated_ThenMacOnlyRestrictionsDoNotApply() throws {
    let profile = BlockedProfiles(name: "iPad", enableAllowModeDomains: true)
    context.insert(profile)

    _ = try BlockedProfiles.updateProfile(
      profile, in: context, enableAdultContentBlocking: true, enableIPadSync: true)

    XCTAssertTrue(profile.enableAllowModeDomains)
    XCTAssertTrue(profile.enableAdultContentBlocking)
    XCTAssertFalse(profile.enableMacSync)
  }

  func testGivenIPadSyncProfile_WhenCloned_ThenCloneKeepsIPadSync() throws {
    let source = BlockedProfiles(name: "Source", enableIPadSync: true)
    context.insert(source)

    let clone = try BlockedProfiles.cloneProfile(source, in: context, newName: "Copy")

    XCTAssertTrue(clone.enableIPadSync)
  }

  func testGivenSnapshotWrittenBeforeIPadSync_WhenDecoded_ThenFlagIsNil() throws {
    let current = BlockedProfiles.getSnapshot(for: BlockedProfiles(name: "Old"))
    var object = try XCTUnwrap(
      JSONSerialization.jsonObject(with: JSONEncoder().encode(current)) as? [String: Any])
    object.removeValue(forKey: "enableIPadSync")

    let decoded = try JSONDecoder().decode(
      SharedData.ProfileSnapshot.self, from: JSONSerialization.data(withJSONObject: object))

    XCTAssertNil(decoded.enableIPadSync)
  }

  func testGivenIPadSyncProfile_WhenDraftLoaded_ThenToggleReflectsIt() {
    let draft = BlockedProfileDraft(profile: BlockedProfiles(name: "iPad", enableIPadSync: true))
    XCTAssertTrue(draft.enableIPadSync)
    XCTAssertFalse(BlockedProfileDraft().enableIPadSync)
  }
}
