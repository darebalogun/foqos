import CoreServices
import XCTest

final class KeepRunningPolicyTests: XCTestCase {
  func testGivenAgentLaunchedInstance_WhenDeciding_ThenItRuns() {
    XCTAssertEqual(
      KeepRunningPolicy.launchRole(launchedByAgent: true, agentEnabled: true), .run)
  }

  func testGivenAgentOff_WhenUserOpensApp_ThenItRunsOnItsOwn() {
    XCTAssertEqual(
      KeepRunningPolicy.launchRole(launchedByAgent: false, agentEnabled: false), .run)
  }

  func testGivenAgentOn_WhenUserOpensApp_ThenItHandsOffToTheAgent() {
    XCTAssertEqual(
      KeepRunningPolicy.launchRole(launchedByAgent: false, agentEnabled: true), .handOffToAgent)
  }

  func testGivenEnvironment_WhenCheckingAgentLaunch_ThenOnlyTheMarkerCounts() {
    XCTAssertTrue(
      KeepRunningPolicy.isLaunchedByAgent(environment: [KeepRunningPolicy.agentEnvironmentKey: "1"])
    )
    XCTAssertFalse(KeepRunningPolicy.isLaunchedByAgent(environment: [:]))
    XCTAssertFalse(
      KeepRunningPolicy.isLaunchedByAgent(environment: [KeepRunningPolicy.agentEnvironmentKey: "0"])
    )
  }

  func testGivenNoActiveSession_WhenAskedToQuit_ThenQuitIsAllowed() {
    XCTAssertTrue(KeepRunningPolicy.allowsTermination(sessionActive: false, quitReason: nil))
    XCTAssertTrue(
      KeepRunningPolicy.allowsTermination(sessionActive: false, quitReason: nil, isAppleEvent: true)
    )
  }

  func testGivenActiveSession_WhenAnotherAppSendsQuit_ThenQuitIsRefused() {
    XCTAssertFalse(
      KeepRunningPolicy.allowsTermination(sessionActive: true, quitReason: nil, isAppleEvent: true))
  }

  func testGivenActiveSession_WhenSystemLogsOutRestartsOrShutsDown_ThenQuitIsAllowed() {
    for reason in [
      kAELogOut, kAEReallyLogOut, kAEShowRestartDialog, kAERestart, kAEShowShutdownDialog,
      kAEShutDown,
    ] {
      XCTAssertTrue(
        KeepRunningPolicy.allowsTermination(
          sessionActive: true, quitReason: OSType(reason), isAppleEvent: true),
        "reason \(reason)")
    }
  }

  func testGivenActiveSession_WhenQuitIsInternal_ThenQuitIsAllowed() {
    // In-process terminate (for example Sparkle installing an update) carries no Apple Event.
    XCTAssertTrue(
      KeepRunningPolicy.allowsTermination(sessionActive: true, quitReason: nil, isAppleEvent: false)
    )
  }
}
