import CloudKit
import FamilyControls
import XCTest

@testable import foqos

final class IPadReceiverModeTests: XCTestCase {
  private let t0 = Date(timeIntervalSince1970: 1_800_000_000)
  private let work = UUID(uuidString: "52990B36-727A-40CA-9427-E26434984634")!
  private let study = UUID(uuidString: "0F6A8C1E-3B7D-4E2A-9C51-7A2D9E4B6F10")!
  private let suiteName = "IPadReceiverModeTests"
  private var defaults: UserDefaults!

  override func setUp() {
    super.setUp()
    UserDefaults().removePersistentDomain(forName: suiteName)
    defaults = UserDefaults(suiteName: suiteName)
  }

  override func tearDown() {
    UserDefaults().removePersistentDomain(forName: suiteName)
    defaults = nil
    super.tearDown()
  }

  // MARK: - Profile catalog

  func testGivenProfiles_WhenBuildingCatalog_ThenOnlyIPadSyncProfilesInOrder() {
    let catalog = IPadProfileCatalog.make(
      from: [
        snapshot(id: study, name: "Study", order: 2, iPadSync: true),
        snapshot(id: UUID(), name: "Mac only", order: 0, iPadSync: false),
        snapshot(id: work, name: "Work", order: 1, iPadSync: true),
      ], now: t0)

    XCTAssertEqual(
      catalog.profiles,
      [.init(profileId: work, name: "Work"), .init(profileId: study, name: "Study")])
    XCTAssertEqual(catalog.updatedAt, t0)
  }

  func testGivenCatalog_WhenEncoded_ThenCarriesNoSelectionsOrTokens() throws {
    let catalog = IPadProfileCatalog.make(
      from: [snapshot(id: work, name: "Work", order: 0, iPadSync: true)], now: t0)
    let object = try XCTUnwrap(
      JSONSerialization.jsonObject(with: JSONEncoder().encode(catalog)) as? [String: Any])
    let entry = try XCTUnwrap((object["profiles"] as? [[String: Any]])?.first)

    XCTAssertEqual(Set(object.keys), ["profiles", "updatedAt"])
    XCTAssertEqual(Set(entry.keys), ["profileId", "name"])
  }

  func testGivenCatalogData_WhenDecoded_ThenRoundTripsAndToleratesGarbage() throws {
    let catalog = IPadProfileCatalog.make(
      from: [snapshot(id: work, name: "Work", order: 0, iPadSync: true)], now: t0)
    XCTAssertEqual(IPadProfileCatalog.decode(try JSONEncoder().encode(catalog)), catalog)
    XCTAssertNil(IPadProfileCatalog.decode(Data("nope".utf8)))
  }

  func testGivenSameProfilesAtLaterTime_WhenComparingCatalogs_ThenNoRepublishNeeded() {
    let snapshots = [snapshot(id: work, name: "Work", order: 0, iPadSync: true)]
    let first = IPadProfileCatalog.make(from: snapshots, now: t0)
    let later = IPadProfileCatalog.make(from: snapshots, now: t0.addingTimeInterval(60))
    let renamed = IPadProfileCatalog.make(
      from: [snapshot(id: work, name: "Deep work", order: 0, iPadSync: true)], now: t0)

    XCTAssertFalse(IPadProfileCatalog.needsPublish(later, current: first))
    XCTAssertTrue(IPadProfileCatalog.needsPublish(renamed, current: first))
    XCTAssertTrue(IPadProfileCatalog.needsPublish(first, current: nil))
  }

  // MARK: - Local app picks

  func testGivenNoPick_WhenReadingSelection_ThenNil() {
    XCTAssertNil(IPadProfileSelectionStore(defaults: defaults).selection(for: work))
  }

  func testGivenPick_WhenSavedAndReadFromANewStore_ThenRoundTrips() {
    let selection = FamilyActivitySelection(includeEntireCategory: true)
    IPadProfileSelectionStore(defaults: defaults).setSelection(selection, for: work)

    let store = IPadProfileSelectionStore(defaults: defaults)
    XCTAssertEqual(store.selection(for: work), selection)
    XCTAssertNil(store.selection(for: study))
  }

  func testGivenPick_WhenRemoved_ThenGone() {
    let store = IPadProfileSelectionStore(defaults: defaults)
    store.setSelection(FamilyActivitySelection(), for: work)
    store.removeSelection(for: work)
    XCTAssertNil(store.selection(for: work))
  }

  // MARK: - Re-apply after picking apps

  func testGivenAlreadyAppliedUpdate_WhenForcedSync_ThenReappliedWithNewPicks() async {
    let record = ActiveSessionCloudRecord(
      profileId: work, state: .active, sessionId: "s", updatedAt: t0, sequence: 1)
    let applier = ToggleApplier()
    let receiver = IPadSyncReceiver(applier: applier, store: Memory(), now: { self.t0 })
    let engine = IPadSyncEngine(reader: Reader(record: record.makeRecord()), receiver: receiver)

    let first = await engine.sync(.launch)
    applier.hasPicks = true
    let skipped = await engine.sync(.foreground)
    let forced = await engine.sync(.selectionChanged, force: true)

    XCTAssertEqual(first, .applied(.missingSelection(work)))
    XCTAssertEqual(skipped, .applied(.skippedStale))
    XCTAssertEqual(forced, .applied(.shielded(work)))
  }

  // MARK: - Receiver-only

  func testGivenIPad_WhenCheckingKVSPublishGate_ThenNeverPublishes() {
    XCTAssertFalse(ActiveProfileSyncStore.shouldPublish(isReceiverDevice: true))
    XCTAssertTrue(ActiveProfileSyncStore.shouldPublish(isReceiverDevice: false))
  }

  private func snapshot(id: UUID, name: String, order: Int, iPadSync: Bool)
    -> SharedData.ProfileSnapshot
  {
    BlockedProfiles.getSnapshot(
      for: BlockedProfiles(id: id, name: name, enableIPadSync: iPadSync, order: order))
  }
}

private struct Reader: ActiveSessionCloudReading {
  let record: CKRecord
  func fetchActiveSession() async throws -> CKRecord? { record }
}

private final class ToggleApplier: IPadShieldApplying {
  var hasPicks = false
  func shield(profileId: UUID, web: IPadWebRules, apps: IPadSyncedApps) -> Bool { hasPicks }
  func lift() {}
}

private final class Memory: IPadSyncReceiverStore {
  var state: IPadSyncReceiverState?
  func load() -> IPadSyncReceiverState? { state }
  func save(_ state: IPadSyncReceiverState) { self.state = state }
}
