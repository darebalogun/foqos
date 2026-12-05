import XCTest

@testable import foqos

final class IPadSyncReceiverTests: XCTestCase {
  private let t0 = Date(timeIntervalSince1970: 1_800_000_000)
  private let work = UUID(uuidString: "52990B36-727A-40CA-9427-E26434984634")!
  private let study = UUID(uuidString: "0F6A8C1E-3B7D-4E2A-9C51-7A2D9E4B6F10")!
  private var applier: FakeShieldApplier!
  private var store: InMemoryReceiverStore!

  override func setUp() {
    super.setUp()
    applier = FakeShieldApplier(configuredProfiles: [work])
    store = InMemoryReceiverStore()
  }

  private func receiver(_ policy: IPadUnknownStatePolicy = .keepCurrent) -> IPadSyncReceiver {
    IPadSyncReceiver(applier: applier, store: store, unknownStatePolicy: policy, now: { self.t0 })
  }

  private func record(_ state: ActiveProfileSyncRecord.State, profile: UUID? = nil, seq: Int64)
    -> ActiveSessionCloudRecord
  {
    ActiveSessionCloudRecord(
      profileId: profile, state: state, sessionId: profile == nil ? nil : "s", updatedAt: t0,
      sequence: seq)
  }

  func testGivenActiveRecord_WhenReceived_ThenShieldsAndRemembersIt() {
    let outcome = receiver().receive(record(.active, profile: work, seq: 1))

    XCTAssertEqual(outcome, .shielded(work))
    XCTAssertEqual(applier.calls, [.shield(work)])
    XCTAssertEqual(
      store.state,
      IPadSyncReceiverState(
        lastApplied: IPadSyncMarker(sequence: 1, updatedAt: t0), shieldedProfileId: work))
  }

  func testGivenShielded_WhenInactiveOrBreakOrPausedArrives_ThenLifts() {
    for (index, state) in [ActiveProfileSyncRecord.State.inactive, .breakActive, .paused]
      .enumerated()
    {
      let base = Int64(index * 2)
      let sut = receiver()
      sut.receive(record(.active, profile: work, seq: base + 1))
      applier.calls = []

      XCTAssertEqual(sut.receive(record(state, profile: work, seq: base + 2)), .lifted, "\(state)")
      XCTAssertEqual(applier.calls, [.lift], "\(state)")
      XCTAssertNil(store.state?.shieldedProfileId, "\(state)")
    }
  }

  func testGivenSameUpdateTwice_WhenReceived_ThenSecondIsSkipped() {
    let sut = receiver()
    sut.receive(record(.active, profile: work, seq: 1))
    applier.calls = []

    XCTAssertEqual(sut.receive(record(.active, profile: work, seq: 1)), .skippedStale)
    XCTAssertEqual(applier.calls, [])
  }

  func testGivenStaleUpdate_WhenForced_ThenAppliedAnyway() {
    let sut = receiver()
    sut.receive(record(.active, profile: work, seq: 5))

    XCTAssertEqual(
      sut.receive(record(.active, profile: work, seq: 5), force: true), .shielded(work))
  }

  func testGivenProfileWithoutLocalSelection_WhenActiveArrives_ThenLiftsAndReportsIt() {
    let sut = receiver()
    sut.receive(record(.active, profile: work, seq: 1))
    applier.calls = []

    XCTAssertEqual(sut.receive(record(.active, profile: study, seq: 2)), .missingSelection(study))
    XCTAssertEqual(applier.calls, [.shield(study), .lift])
    XCTAssertNil(store.state?.shieldedProfileId)
  }

  func testGivenStateRestoredFromStore_WhenOlderUpdateArrives_ThenSkipped() {
    store.state = IPadSyncReceiverState(
      lastApplied: IPadSyncMarker(sequence: 10, updatedAt: t0), shieldedProfileId: work)

    XCTAssertEqual(receiver().receive(record(.inactive, seq: 9)), .skippedStale)
  }

  func testGivenKeepCurrentPolicy_WhenUndecodableUpdateArrives_ThenNothingChanges() {
    let sut = receiver(.keepCurrent)
    sut.receive(record(.active, profile: work, seq: 1))
    applier.calls = []

    XCTAssertEqual(sut.receiveUndecodable(), .unchanged)
    XCTAssertEqual(applier.calls, [])
  }

  func testGivenFailOpenPolicy_WhenUndecodableUpdateArrives_ThenLifts() {
    let sut = receiver(.lift)
    sut.receive(record(.active, profile: work, seq: 1))
    applier.calls = []

    XCTAssertEqual(sut.receiveUndecodable(), .lifted)
    XCTAssertEqual(applier.calls, [.lift])
    XCTAssertNil(store.state?.shieldedProfileId)
  }

  func testGivenFailClosedPolicy_WhenUndecodableUpdateArrives_ThenReappliesLastShield() {
    let sut = receiver(.shieldLastProfile)
    sut.receive(record(.active, profile: work, seq: 1))
    applier.calls = []

    XCTAssertEqual(sut.receiveUndecodable(), .shielded(work))
    XCTAssertEqual(applier.calls, [.shield(work)])
  }

  func testGivenFailClosedPolicyWithNothingShielded_WhenUndecodableArrives_ThenUnchanged() {
    XCTAssertEqual(receiver(.shieldLastProfile).receiveUndecodable(), .unchanged)
    XCTAssertEqual(applier.calls, [])
  }

  func testGivenDefaultPolicy_WhenUndecodableUpdateArrives_ThenFailsClosed() {
    let sut = IPadSyncReceiver(applier: applier, store: store, now: { self.t0 })
    sut.receive(record(.active, profile: work, seq: 1))
    applier.calls = []

    XCTAssertEqual(sut.receiveUndecodable(), .shielded(work))
    XCTAssertEqual(applier.calls, [.shield(work)])
  }

  func testGivenFailClosedPolicyAndReadableProfile_WhenUndecodableArrives_ThenShieldsThatProfile() {
    let sut = receiver(.shieldLastProfile)

    XCTAssertEqual(sut.receiveUndecodable(profileIdHint: work), .shielded(work))
    XCTAssertEqual(applier.calls, [.shield(work)])
    XCTAssertEqual(store.state?.shieldedProfileId, work)
  }

  func testGivenFailClosedPolicyAndHintWithoutPicks_WhenUndecodableArrives_ThenFallsBackToLast() {
    applier = FakeShieldApplier(configuredProfiles: [work])
    let sut = receiver(.shieldLastProfile)
    sut.receive(record(.active, profile: work, seq: 1))
    applier.calls = []

    XCTAssertEqual(sut.receiveUndecodable(profileIdHint: study), .shielded(work))
  }

  func testGivenOtherPolicies_WhenUndecodableArrivesWithHint_ThenHintIsIgnored() {
    XCTAssertEqual(receiver(.keepCurrent).receiveUndecodable(profileIdHint: work), .unchanged)
    XCTAssertEqual(applier.calls, [])
  }

  func testGivenRecordWithWebsites_WhenReceived_ThenAppliesThemAndRemembersThem() {
    let web = IPadWebRules(domains: ["example.com"], mode: .block)
    let value = ActiveSessionCloudRecord(
      profileId: work, state: .active, sessionId: "s", updatedAt: t0, sequence: 1, web: web)

    XCTAssertEqual(receiver().receive(value), .shielded(work))
    XCTAssertEqual(applier.webApplied, [web])
    XCTAssertEqual(store.state?.shieldedWeb, web)
  }

  func testGivenNoAppPicksButWebsites_WhenReceived_ThenStillBlocksWebsites() {
    let value = ActiveSessionCloudRecord(
      profileId: study, state: .active, sessionId: "s", updatedAt: t0, sequence: 1,
      web: IPadWebRules(domains: ["example.com"], mode: .block))

    XCTAssertEqual(receiver().receive(value), .shielded(study))
  }

  func testGivenFailClosed_WhenUndecodableArrives_ThenReappliesLastWebsites() {
    let web = IPadWebRules(domains: ["example.com"], mode: .allowOnly)
    let sut = receiver(.shieldLastProfile)
    sut.receive(
      ActiveSessionCloudRecord(
        profileId: work, state: .active, sessionId: "s", updatedAt: t0, sequence: 1, web: web))
    applier.webApplied = []

    XCTAssertEqual(sut.receiveUndecodable(), .shielded(work))
    XCTAssertEqual(applier.webApplied, [web])
  }

  func testGivenStateSavedBeforeWebSync_WhenLoaded_ThenDecodesWithoutWebsites() throws {
    let old =
      #"{"lastApplied":{"sequence":3,"updatedAt":0},"shieldedProfileId":"52990B36-727A-40CA-9427-E26434984634"}"#
    let state = try JSONDecoder().decode(IPadSyncReceiverState.self, from: Data(old.utf8))

    XCTAssertEqual(state.shieldedProfileId, work)
    XCTAssertNil(state.shieldedWeb)
  }

  func testGivenRecordWithSyncedApps_WhenReceived_ThenPassesThemAndRemembersThem() {
    let apps = IPadSyncedApps(selectionData: Data([1, 2, 3]))
    let value = ActiveSessionCloudRecord(
      profileId: study, state: .active, sessionId: "s", updatedAt: t0, sequence: 1, apps: apps)

    XCTAssertEqual(receiver().receive(value), .shielded(study))
    XCTAssertEqual(applier.appsApplied, [apps])
    XCTAssertEqual(store.state?.shieldedApps, apps)
  }

  func testGivenWebRules_WhenChecked_ThenAllowOnlyAlwaysBlocksAndEmptyBlockListDoesNot() {
    XCTAssertFalse(IPadWebRules.none.blocksAnything)
    XCTAssertTrue(IPadWebRules(domains: [], mode: .allowOnly).blocksAnything)
    XCTAssertTrue(IPadWebRules(domains: ["a.com"], mode: .block).blocksAnything)
  }

  func testGivenUserDefaultsStore_WhenSavedAndLoaded_ThenStateRoundTrips() {
    let suite = "IPadSyncReceiverTests"
    UserDefaults().removePersistentDomain(forName: suite)
    defer { UserDefaults().removePersistentDomain(forName: suite) }
    let defaults = UserDefaults(suiteName: suite)!
    let state = IPadSyncReceiverState(
      lastApplied: IPadSyncMarker(sequence: 3, updatedAt: t0), shieldedProfileId: work)

    XCTAssertNil(UserDefaultsIPadSyncReceiverStore(defaults: defaults).load())
    UserDefaultsIPadSyncReceiverStore(defaults: defaults).save(state)

    XCTAssertEqual(UserDefaultsIPadSyncReceiverStore(defaults: defaults).load(), state)
  }
}

private final class FakeShieldApplier: IPadShieldApplying {
  enum Call: Equatable {
    case shield(UUID)
    case lift
  }

  let configuredProfiles: Set<UUID>
  var calls: [Call] = []
  var webApplied: [IPadWebRules] = []
  var appsApplied: [IPadSyncedApps] = []

  init(configuredProfiles: Set<UUID>) { self.configuredProfiles = configuredProfiles }

  /// Like the real applier: succeeds with app picks or with website rules to apply.
  func shield(profileId: UUID, web: IPadWebRules, apps: IPadSyncedApps) -> Bool {
    calls.append(.shield(profileId))
    webApplied.append(web)
    appsApplied.append(apps)
    return configuredProfiles.contains(profileId) || web.blocksAnything || apps.blocksAnything
  }

  func lift() { calls.append(.lift) }
}

private final class InMemoryReceiverStore: IPadSyncReceiverStore {
  var state: IPadSyncReceiverState?
  func load() -> IPadSyncReceiverState? { state }
  func save(_ state: IPadSyncReceiverState) { self.state = state }
}
