import CloudKit
import UIKit
import XCTest

@testable import foqos

final class IPadSyncEngineTests: XCTestCase {
  private let t0 = Date(timeIntervalSince1970: 1_800_000_000)
  private let work = UUID(uuidString: "52990B36-727A-40CA-9427-E26434984634")!

  private func makeEngine(reader: FakeReader, policy: IPadUnknownStatePolicy = .keepCurrent)
    -> (IPadSyncEngine, RecordingApplier)
  {
    let applier = RecordingApplier()
    let receiver = IPadSyncReceiver(
      applier: applier, store: MemoryStore(), unknownStatePolicy: policy, now: { self.t0 })
    return (IPadSyncEngine(reader: reader, receiver: receiver), applier)
  }

  func testGivenActiveRecordInCloudKit_WhenSyncing_ThenReceiverShields() async {
    let record = ActiveSessionCloudRecord(
      profileId: work, state: .active, sessionId: "s", updatedAt: t0, sequence: 1)
    let (engine, applier) = makeEngine(reader: FakeReader(result: .success(record.makeRecord())))

    let result = await engine.sync(.push)

    XCTAssertEqual(result, .applied(.shielded(work)))
    XCTAssertEqual(applier.shielded, [work])
  }

  func testGivenNoRecordYet_WhenSyncing_ThenNothingIsApplied() async {
    let (engine, applier) = makeEngine(reader: FakeReader(result: .success(nil)))

    let result = await engine.sync(.launch)

    XCTAssertEqual(result, .noRecord)
    XCTAssertEqual(applier.liftCount, 0)
  }

  func testGivenZoneNotCreatedYet_WhenSyncing_ThenTreatedAsNoRecord() async {
    let (engine, _) = makeEngine(
      reader: FakeReader(result: .failure(ActiveSessionCloudPublisher.SaveError.zoneMissing)))

    let result = await engine.sync(.foreground)
    XCTAssertEqual(result, .noRecord)
  }

  func testGivenFetchFails_WhenSyncing_ThenShieldIsLeftAlone() async {
    let (engine, applier) = makeEngine(
      reader: FakeReader(result: .failure(CKError(.networkUnavailable))))

    let result = await engine.sync(.kvsChange)

    XCTAssertEqual(result, .fetchFailed)
    XCTAssertEqual(applier.liftCount, 0)
    XCTAssertEqual(applier.shielded, [])
  }

  func testGivenUndecodableRecord_WhenSyncing_ThenUnknownStatePolicyApplies() async {
    let bad = CKRecord(
      recordType: ActiveSessionCloudRecord.recordType, recordID: ActiveSessionCloudRecord.recordID)
    bad["state"] = "somethingNew"
    bad["updatedAt"] = t0
    let (engine, applier) = makeEngine(reader: FakeReader(result: .success(bad)), policy: .lift)

    let result = await engine.sync(.push)

    XCTAssertEqual(result, .applied(.lifted))
    XCTAssertEqual(applier.liftCount, 1)
  }

  func testGivenUnknownStateNamingAProfile_WhenSyncingWithDefaultPolicy_ThenShieldsIt() async {
    let bad = CKRecord(
      recordType: ActiveSessionCloudRecord.recordType, recordID: ActiveSessionCloudRecord.recordID)
    bad["state"] = "somethingNew"
    bad["profileId"] = work.uuidString
    bad["updatedAt"] = t0
    let applier = RecordingApplier()
    let receiver = IPadSyncReceiver(applier: applier, store: MemoryStore(), now: { self.t0 })
    let engine = IPadSyncEngine(reader: FakeReader(result: .success(bad)), receiver: receiver)

    let result = await engine.sync(.push)

    XCTAssertEqual(result, .applied(.shielded(work)))
    XCTAssertEqual(applier.shielded, [work])
  }

  // MARK: - Push helpers

  func testGivenSubscription_WhenBuilt_ThenVisibleMutableDatabaseSubscriptionWithFixedID() {
    let subscription = IPadSyncPush.makeSubscription()
    let info = subscription.notificationInfo

    XCTAssertEqual(subscription.subscriptionID, "foqos-active-session")
    XCTAssertEqual(info?.shouldSendMutableContent, true)
    XCTAssertEqual(info?.shouldSendContentAvailable, false)
    XCTAssertEqual(info?.title, "Foqos")
    XCTAssertNotNil(info?.alertBody)
    XCTAssertNil(info?.soundName)
  }

  func testGivenCloudKitPayloadForOurSubscription_WhenChecked_ThenRecognised() {
    let payload: [AnyHashable: Any] = [
      "aps": ["content-available": 1],
      "ck": [
        "ce": 2, "cid": "iCloud.com.darebalogun.foqos", "nid": UUID().uuidString,
        "met": [
          "dbs": 1, "sid": "foqos-active-session", "zid": "FoqosSync", "zoid": "_defaultOwner",
        ],
      ],
    ]
    XCTAssertTrue(IPadSyncPush.isActiveSessionPush(payload))
  }

  func testGivenOtherPayloads_WhenChecked_ThenIgnored() {
    XCTAssertFalse(IPadSyncPush.isActiveSessionPush(["aps": ["content-available": 1]]))
    XCTAssertFalse(
      IPadSyncPush.isActiveSessionPush([
        "ck": ["ce": 2, "nid": UUID().uuidString, "met": ["dbs": 1, "sid": "something-else"]]
      ]))
  }

  func testGivenSyncResults_WhenMappedForBackgroundFetch_ThenMatch() {
    XCTAssertEqual(IPadSyncPush.fetchResult(for: .applied(.lifted)), .newData)
    XCTAssertEqual(IPadSyncPush.fetchResult(for: .applied(.skippedStale)), .noData)
    XCTAssertEqual(IPadSyncPush.fetchResult(for: .applied(.unchanged)), .noData)
    XCTAssertEqual(IPadSyncPush.fetchResult(for: .noRecord), .noData)
    XCTAssertEqual(IPadSyncPush.fetchResult(for: .fetchFailed), .failed)
  }
}

private struct FakeReader: ActiveSessionCloudReading {
  let result: Result<CKRecord?, Error>
  func fetchActiveSession() async throws -> CKRecord? { try result.get() }
}

private final class RecordingApplier: IPadShieldApplying {
  var shielded: [UUID] = []
  var liftCount = 0
  func shield(profileId: UUID, web: IPadWebRules, apps: IPadSyncedApps) -> Bool {
    shielded.append(profileId)
    return true
  }
  func lift() { liftCount += 1 }
}

private final class MemoryStore: IPadSyncReceiverStore {
  var state: IPadSyncReceiverState?
  func load() -> IPadSyncReceiverState? { state }
  func save(_ state: IPadSyncReceiverState) { self.state = state }
}
