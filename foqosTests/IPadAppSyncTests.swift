import CloudKit
import FamilyControls
import XCTest

@testable import foqos

final class IPadAppSyncTests: XCTestCase {
  private let t0 = Date(timeIntervalSince1970: 1_800_000_000)
  private let profileId = UUID(uuidString: "52990B36-727A-40CA-9427-E26434984634")!
  private let suite = "IPadAppSyncTests"
  private var defaults: UserDefaults!

  override func setUp() {
    super.setUp()
    UserDefaults().removePersistentDomain(forName: suite)
    defaults = UserDefaults(suiteName: suite)
  }

  override func tearDown() {
    UserDefaults().removePersistentDomain(forName: suite)
    UserDefaults().removePersistentDomain(forName: suite + ".launch")
    super.tearDown()
  }

  // MARK: - Switch

  func testGivenNothingStored_WhenReadingMode_ThenSyncsTheIPhonePicks() {
    XCTAssertEqual(IPadAppSyncMode.current(defaults: defaults), .syncedSelection)
  }

  func testGivenStoredMode_WhenReading_ThenReturnsItAndIgnoresUnknownValues() {
    defaults.set("localPicks", forKey: IPadAppSyncMode.storeKey)
    XCTAssertEqual(IPadAppSyncMode.current(defaults: defaults), .localPicks)
    defaults.set("sharedCatalog", forKey: IPadAppSyncMode.storeKey)
    XCTAssertEqual(IPadAppSyncMode.current(defaults: defaults), .syncedSelection)
  }

  func testGivenLaunchArgument_WhenAdopted_ThenCopiedToSharedDefaults() {
    let launch = UserDefaults(suiteName: suite + ".launch")!
    launch.set("localPicks", forKey: IPadAppSyncMode.launchArgumentKey)

    IPadAppSyncMode.adoptLaunchArgument(from: launch, into: defaults)

    XCTAssertEqual(IPadAppSyncMode.current(defaults: defaults), .localPicks)
  }

  // MARK: - CloudKit record

  func testGivenSyncedApps_WhenRoundTrippedThroughRecord_ThenPreserved() throws {
    let apps = IPadSyncedApps(selectionData: Data([1, 2, 3]))
    let record = ActiveSessionCloudRecord(
      profileId: profileId, state: .active, sessionId: "s", updatedAt: t0, apps: apps
    ).makeRecord()

    XCTAssertEqual(record["appSelection"] as? Data, Data([1, 2, 3]))
    XCTAssertEqual(try ActiveSessionCloudRecord(record: record).apps, apps)
  }

  func testGivenRecordWithoutAppField_WhenDecoded_ThenNoSyncedApps() throws {
    let record = ActiveSessionCloudRecord(
      profileId: profileId, state: .active, sessionId: "s", updatedAt: t0
    ).makeRecord()

    XCTAssertNil(record["appSelection"])
    XCTAssertEqual(try ActiveSessionCloudRecord(record: record).apps, .none)
  }

  func testGivenServerRecordWithApps_WhenApplyingInactive_ThenAppFieldIsCleared() {
    let server = ActiveSessionCloudRecord(
      profileId: profileId, state: .active, sessionId: "s", updatedAt: t0,
      apps: IPadSyncedApps(selectionData: Data([1]))
    ).makeRecord()

    ActiveSessionCloudRecord(profileId: nil, state: .inactive, sessionId: nil, updatedAt: t0)
      .apply(to: server)

    XCTAssertNil(server["appSelection"])
  }

  // MARK: - Publisher

  func testGivenSyncMode_WhenBuildingRecord_ThenSendsTheProfileSelection() throws {
    let record = publish(mode: .syncedSelection)

    let data = try XCTUnwrap(record.apps.selectionData)
    XCTAssertNoThrow(try JSONDecoder().decode(FamilyActivitySelection.self, from: data))
  }

  func testGivenLocalPicksMode_WhenBuildingRecord_ThenNoAppsAreSent() {
    XCTAssertEqual(publish(mode: .localPicks).apps, .none)
  }

  func testGivenEndedSession_WhenBuildingRecord_ThenNoApps() {
    let record = ActiveSessionCloudPublisher.record(
      session: nil, profile: profile(), sequence: 1, now: t0, appSyncMode: .syncedSelection)
    XCTAssertEqual(record.apps, .none)
  }

  // MARK: - Choosing what the iPad shields

  func testGivenSyncedSelectionOnly_WhenResolving_ThenUsesIt() throws {
    let synced = try JSONEncoder().encode(FamilyActivitySelection())
    XCTAssertEqual(
      IPadAppSelectionResolver.resolve(mode: .syncedSelection, synced: synced, local: nil).source,
      .synced)
  }

  func testGivenSyncedAndLocalPicks_WhenResolving_ThenShieldsBoth() throws {
    let synced = try JSONEncoder().encode(FamilyActivitySelection())
    XCTAssertEqual(
      IPadAppSelectionResolver.resolve(
        mode: .syncedSelection, synced: synced, local: FamilyActivitySelection()
      ).source, .both)
  }

  func testGivenGarbageSyncedSelection_WhenResolving_ThenFallsBackToLocalPicks() {
    XCTAssertEqual(
      IPadAppSelectionResolver.resolve(
        mode: .syncedSelection, synced: Data("garbage".utf8), local: FamilyActivitySelection()
      ).source, .local)
  }

  func testGivenLocalPicksMode_WhenResolving_ThenIgnoresSyncedSelection() throws {
    let synced = try JSONEncoder().encode(FamilyActivitySelection())
    XCTAssertEqual(
      IPadAppSelectionResolver.resolve(
        mode: .localPicks, synced: synced, local: FamilyActivitySelection()
      ).source, .local)
  }

  func testGivenNothingToUse_WhenResolving_ThenNone() {
    XCTAssertEqual(
      IPadAppSelectionResolver.resolve(mode: .syncedSelection, synced: nil, local: nil).source,
      .none)
  }

  // MARK: - Helpers

  private func profile() -> SharedData.ProfileSnapshot {
    BlockedProfiles.getSnapshot(
      for: BlockedProfiles(id: profileId, name: "Work", enableIPadSync: true))
  }

  private func publish(mode: IPadAppSyncMode) -> ActiveSessionCloudRecord {
    let session = SharedData.SessionSnapshot(
      id: "s", tag: "tag", blockedProfileId: profileId, startTime: t0, endTime: nil,
      breakStartTime: nil, breakEndTime: nil, pauseStartTime: nil, pauseEndTime: nil,
      forceStarted: false)
    return ActiveSessionCloudPublisher.record(
      session: session, profile: profile(), sequence: 1, now: t0, appSyncMode: mode)
  }
}
