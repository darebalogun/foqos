import BackgroundTasks
import XCTest

@testable import foqos

final class IPadSyncRefreshTests: XCTestCase {
  private let t0 = Date(timeIntervalSince1970: 1_800_000_000)

  func testGivenNow_WhenRequestIsBuilt_ThenAsksForRefreshInFifteenMinutes() {
    let request = IPadSyncRefresh.makeRequest(now: t0)

    XCTAssertEqual(request.identifier, "com.darebalogun.foqos.ipadSyncRefresh")
    XCTAssertEqual(request.earliestBeginDate, t0.addingTimeInterval(15 * 60))
  }

  func testGivenAppInfoPlist_WhenRead_ThenRefreshIdentifierIsPermittedAlongsideExisting() {
    let permitted =
      Bundle.main.object(forInfoDictionaryKey: "BGTaskSchedulerPermittedIdentifiers") as? [String]

    XCTAssertEqual(permitted?.contains(IPadSyncRefresh.identifier), true)
    XCTAssertEqual(permitted?.contains("com.foqos.backgroundprocessing"), true)
  }

  func testGivenSyncResults_WhenTaskCompletes_ThenOnlyFetchFailureCountsAsFailure() {
    XCTAssertTrue(IPadSyncRefresh.succeeded(.applied(.shielded(UUID()))))
    XCTAssertTrue(IPadSyncRefresh.succeeded(.applied(.unchanged)))
    XCTAssertTrue(IPadSyncRefresh.succeeded(.noRecord))
    XCTAssertFalse(IPadSyncRefresh.succeeded(.fetchFailed))
  }
}
