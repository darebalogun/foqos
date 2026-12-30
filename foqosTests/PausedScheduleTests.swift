import SwiftData
import XCTest

@testable import foqos

@MainActor
final class PausedScheduleTests: ModelRegressionTestCase {
  private var manager: StrategyManager!

  override func setUpWithError() throws {
    try super.setUpWithError()
    manager = StrategyManager()
  }

  override func tearDownWithError() throws {
    manager.stopTimer()
    manager = nil
    try super.tearDownWithError()
  }

  // MARK: - Setting

  func testGivenNewProfile_WhenCreated_ThenScheduleIsNotPaused() {
    XCTAssertFalse(BlockedProfiles(name: "New").isSchedulePaused)
    XCTAssertFalse(BlockedProfileDraft().isSchedulePaused)
  }

  func testGivenScheduledProfile_WhenPausedAndResumed_ThenScheduleIsKept() throws {
    let schedule = allDaySchedule()
    let profile = try makeProfile(schedule: schedule)

    _ = try BlockedProfiles.updateProfile(profile, in: context, isSchedulePaused: true)

    let stored = try XCTUnwrap(BlockedProfiles.findProfile(byID: profile.id, in: freshContext()))
    XCTAssertTrue(stored.isSchedulePaused)
    XCTAssertEqual(stored.schedule, schedule)
    XCTAssertFalse(stored.hasRunnableSchedule)
    XCTAssertFalse(stored.scheduleIsOutOfSync)
    XCTAssertEqual(SharedData.snapshot(for: profile.id.uuidString)?.isSchedulePaused, true)

    _ = try BlockedProfiles.updateProfile(profile, in: context, isSchedulePaused: false)

    XCTAssertFalse(profile.isSchedulePaused)
    XCTAssertEqual(profile.schedule, schedule)
    XCTAssertTrue(profile.hasRunnableSchedule)
    XCTAssertEqual(SharedData.snapshot(for: profile.id.uuidString)?.isSchedulePaused, false)
  }

  func testGivenDraft_WhenSavedPaused_ThenProfileKeepsItsScheduleTimes() throws {
    let profile = try makeProfile(schedule: allDaySchedule())
    let draft = BlockedProfileDraft(profile: profile)
    draft.isSchedulePaused = true

    let saved = try draft.save(existingProfile: profile, in: context)

    XCTAssertTrue(saved.isSchedulePaused)
    XCTAssertEqual(saved.schedule?.days, Weekday.allCases)
    XCTAssertTrue(BlockedProfileDraft(profile: saved).isSchedulePaused)
  }

  func testGivenRunningSession_WhenPausing_ThenItIsRefused() throws {
    let profile = try makeProfile()
    SharedData.createSessionForSchedular(for: profile.id)

    XCTAssertThrowsError(
      try BlockedProfiles.updateProfile(
        profile, in: context, name: "Renamed", isSchedulePaused: true)
    ) { XCTAssertEqual($0 as? SchedulePauseError, .sessionActive(profileName: "Work")) }
    XCTAssertFalse(profile.isSchedulePaused)
    XCTAssertEqual(profile.name, "Work")
  }

  func testGivenPausedSchedule_WhenCloned_ThenCloneIsPaused() throws {
    let source = try makeProfile(schedule: allDaySchedule(), isPaused: true)
    let clone = try BlockedProfiles.cloneProfile(source, in: context, newName: "Copy")
    XCTAssertTrue(clone.isSchedulePaused)
  }

  func testGivenSnapshotWrittenBeforeSetting_WhenDecoded_ThenFlagIsNil() throws {
    let current = BlockedProfiles.getSnapshot(for: BlockedProfiles(name: "Old"))
    var object = try XCTUnwrap(
      JSONSerialization.jsonObject(with: JSONEncoder().encode(current)) as? [String: Any])
    XCTAssertNotNil(object.removeValue(forKey: "isSchedulePaused"))

    let decoded = try JSONDecoder().decode(
      SharedData.ProfileSnapshot.self, from: JSONSerialization.data(withJSONObject: object))

    XCTAssertNil(decoded.isSchedulePaused)
  }

  // MARK: - Start routes

  func testGivenPausedSchedule_WhenStartedByHand_ThenSessionStarts() throws {
    let profile = try makeProfile(schedule: allDaySchedule(), isPaused: true)
    manager.toggleBlocking(context: context, activeProfile: profile)
    assertRunning(profile)
  }

  func testGivenPausedSchedule_WhenStartedFromShortcut_ThenSessionStarts() throws {
    let profile = try makeProfile(schedule: allDaySchedule(), isPaused: true)
    manager.startSessionFromBackground(profile.id, context: context)
    assertRunning(profile)
  }

  func testGivenPausedSchedule_WhenStartedFromControl_ThenSessionStarts() throws {
    let profile = try makeProfile(schedule: allDaySchedule(), isPaused: true)
    try manager.setProfileActiveFromControl(true, profileID: profile.id, context: context)
    assertRunning(profile)
  }

  func testGivenPausedSchedule_WhenTagLinkOpened_ThenSessionStarts() throws {
    let profile = try makeProfile(schedule: allDaySchedule(), isPaused: true)
    manager.toggleSessionFromDeeplink(
      profile.id.uuidString,
      url: try XCTUnwrap(URL(string: BlockedProfiles.getProfileDeepLink(profile))),
      context: context)
    assertRunning(profile)
  }

  func testGivenSchedule_WhenIntervalStarts_ThenOnlyUnpausedOneStarts() throws {
    let profile = try makeProfile(schedule: allDaySchedule(), isPaused: true)
    ScheduleTimerActivity().start(for: BlockedProfiles.getSnapshot(for: profile))
    XCTAssertNil(SharedData.getActiveSharedSession())

    profile.isSchedulePaused = false
    ScheduleTimerActivity().start(for: BlockedProfiles.getSnapshot(for: profile))
    XCTAssertEqual(SharedData.getActiveSharedSession()?.blockedProfileId, profile.id)
    AppBlockerUtil().deactivateRestrictions()
  }

  func testGivenAnotherSessionActive_WhenPausedScheduleStarts_ThenThatSessionKeepsRunning()
    throws
  {
    let other = SharedData.createSessionForSchedular(for: UUID())
    let profile = try makeProfile(schedule: allDaySchedule(), isPaused: true)
    ScheduleTimerActivity().start(for: BlockedProfiles.getSnapshot(for: profile))
    XCTAssertEqual(SharedData.getActiveSharedSession(), other)
  }

  // MARK: - Helpers

  private func assertRunning(
    _ profile: BlockedProfiles, file: StaticString = #filePath, line: UInt = #line
  ) {
    XCTAssertEqual(
      BlockedProfileSession.mostRecentActiveSession(in: context)?.blockedProfile.id, profile.id,
      file: file, line: line)
    AppBlockerUtil().deactivateRestrictions()
  }

  private func allDaySchedule() -> BlockedProfileSchedule {
    BlockedProfileSchedule(
      days: Weekday.allCases, startHour: 9, startMinute: 0, endHour: 17, endMinute: 0,
      updatedAt: referenceDate)
  }

  private func makeProfile(
    name: String = "Work", schedule: BlockedProfileSchedule? = nil, isPaused: Bool = false
  ) throws -> BlockedProfiles {
    let profile = BlockedProfiles(
      name: name, createdAt: referenceDate, blockingStrategyId: ManualBlockingStrategy.id,
      schedule: schedule)
    profile.isSchedulePaused = isPaused
    context.insert(profile)
    try context.save()
    return profile
  }
}
