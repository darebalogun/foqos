import CloudKit
import UserNotifications
import XCTest

@testable import foqos

final class IPadSyncNotificationTests: XCTestCase {
  private let t0 = Date(timeIntervalSince1970: 1_800_000_000)
  private let work = UUID(uuidString: "52990B36-727A-40CA-9427-E26434984634")!

  private let ourPush: [AnyHashable: Any] = [
    "aps": ["alert": ["title": "Foqos", "body": "Checking"], "mutable-content": 1],
    "ck": [
      "ce": 2, "cid": "iCloud.com.darebalogun.foqos", "nid": "n1",
      "met": [
        "dbs": 1, "sid": "foqos-active-session", "zid": "FoqosSync", "zoid": "_defaultOwner",
      ],
    ],
  ]

  // MARK: - Content mapping

  func testGivenEachSyncResult_WhenMapped_ThenBodyDescribesTheIPad() {
    typealias Content = IPadSyncNotificationContent
    XCTAssertEqual(
      Content.make(for: .applied(.shielded(work)), isShielding: true).body, "Blocking apps")
    XCTAssertEqual(Content.make(for: .applied(.lifted), isShielding: false).body, "Apps unblocked")
    XCTAssertEqual(
      Content.make(for: .applied(.missingSelection(work)), isShielding: false).body,
      "A session started, but no apps are picked on this iPad")
    XCTAssertEqual(Content.make(for: .fetchFailed, isShielding: true).body, "Couldn't check iCloud")
  }

  func testGivenNoChange_WhenMapped_ThenBodyReportsTheCurrentShield() {
    typealias Content = IPadSyncNotificationContent
    for result: IPadSyncEngine.Result in [.applied(.unchanged), .applied(.skippedStale), .noRecord]
    {
      XCTAssertEqual(Content.make(for: result, isShielding: true).body, "Blocking apps")
      XCTAssertEqual(Content.make(for: result, isShielding: false).body, "Apps unblocked")
    }
  }

  func testGivenContent_WhenAppliedToNotification_ThenQuietAndGrouped() {
    let notification = UNMutableNotificationContent()
    notification.sound = .default

    IPadSyncNotificationContent.make(for: .applied(.lifted), isShielding: false)
      .apply(to: notification)

    XCTAssertEqual(notification.title, "Foqos")
    XCTAssertEqual(notification.body, "Apps unblocked")
    XCTAssertEqual(notification.threadIdentifier, "foqos-sync")
    XCTAssertEqual(notification.interruptionLevel, .passive)
    XCTAssertEqual(notification.relevanceScore, 0)
    XCTAssertNil(notification.sound)
  }

  func testGivenDeliveredNotifications_WhenClearing_ThenOnlySyncEntriesAreRemoved() {
    let delivered = [
      (identifier: "a", threadIdentifier: "foqos-sync"),
      (identifier: "warning-1", threadIdentifier: ""),
      (identifier: "b", threadIdentifier: "foqos-sync"),
    ]

    XCTAssertEqual(IPadSyncNotificationContent.identifiersToClear(delivered), ["a", "b"])
  }

  func testGivenAuthorizationStatus_WhenMapped_ThenAccessMatches() {
    XCTAssertEqual(IPadNotificationAccess(.notDetermined), .notAsked)
    XCTAssertEqual(IPadNotificationAccess(.authorized), .allowed)
    XCTAssertEqual(IPadNotificationAccess(.provisional), .allowed)
    XCTAssertEqual(IPadNotificationAccess(.ephemeral), .allowed)
    XCTAssertEqual(IPadNotificationAccess(.denied), .off)
  }

  // MARK: - Extension handler

  func testGivenOtherPush_WhenHandled_ThenContentIsLeftAlone() async {
    let (engine, store, applier) = makeEngine(record: nil)

    let content = await IPadSyncNotificationHandler.content(
      for: ["aps": ["alert": "hi"]], engine: engine, store: store)

    XCTAssertNil(content)
    XCTAssertEqual(applier.calls, 0)
  }

  func testGivenActiveRecord_WhenOurPushIsHandled_ThenShieldsAndSaysSo() async {
    let record = ActiveSessionCloudRecord(
      profileId: work, state: .active, sessionId: "s", updatedAt: t0, sequence: 1)
    let (engine, store, applier) = makeEngine(record: record.makeRecord())

    let content = await IPadSyncNotificationHandler.content(
      for: ourPush, engine: engine, store: store)

    XCTAssertEqual(content?.body, "Blocking apps")
    XCTAssertEqual(applier.shielded, [work])
  }

  func testGivenDuplicatePush_WhenHandled_ThenReportsTheShieldAlreadyInPlace() async {
    let record = ActiveSessionCloudRecord(
      profileId: work, state: .active, sessionId: "s", updatedAt: t0, sequence: 1)
    let (engine, store, _) = makeEngine(record: record.makeRecord())
    _ = await IPadSyncNotificationHandler.content(for: ourPush, engine: engine, store: store)

    let second = await IPadSyncNotificationHandler.content(
      for: ourPush, engine: engine, store: store)

    XCTAssertEqual(second?.body, "Blocking apps")
  }

  func testGivenNoEngine_WhenOurPushIsHandled_ThenSaysItCouldNotCheck() async {
    let content = await IPadSyncNotificationHandler.content(
      for: ourPush, engine: nil, store: nil)

    XCTAssertEqual(content?.body, "Couldn't check iCloud")
  }

  // MARK: - Helpers

  private func makeEngine(record: CKRecord?) -> (
    IPadSyncEngine, NotificationMemoryStore, CountingApplier
  ) {
    let applier = CountingApplier()
    let store = NotificationMemoryStore()
    let receiver = IPadSyncReceiver(applier: applier, store: store, now: { self.t0 })
    return (
      IPadSyncEngine(reader: NotificationFakeReader(record: record), receiver: receiver), store,
      applier
    )
  }
}

private struct NotificationFakeReader: ActiveSessionCloudReading {
  let record: CKRecord?
  func fetchActiveSession() async throws -> CKRecord? { record }
}

private final class CountingApplier: IPadShieldApplying {
  var shielded: [UUID] = []
  var calls = 0
  func shield(profileId: UUID, web: IPadWebRules, apps: IPadSyncedApps) -> Bool {
    calls += 1
    shielded.append(profileId)
    return true
  }
  func lift() { calls += 1 }
}

private final class NotificationMemoryStore: IPadSyncReceiverStore {
  var state: IPadSyncReceiverState?
  func load() -> IPadSyncReceiverState? { state }
  func save(_ state: IPadSyncReceiverState) { self.state = state }
}
