import XCTest

@testable import foqos

final class ActiveSessionSequenceTests: XCTestCase {
  private var defaults: UserDefaults!
  private let suiteName = "ActiveSessionSequenceTests"
  private let t0 = Date(timeIntervalSince1970: 1_800_000_000)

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

  func testGivenNoStoredSequence_WhenNext_ThenStartsAtCurrentMilliseconds() {
    XCTAssertEqual(ActiveSessionSequence.next(defaults: defaults, now: t0), 1_800_000_000_000)
  }

  func testGivenTwoCallsInTheSameMillisecond_WhenNext_ThenStillIncreases() {
    let first = ActiveSessionSequence.next(defaults: defaults, now: t0)
    let second = ActiveSessionSequence.next(defaults: defaults, now: t0)
    XCTAssertEqual(second, first + 1)
  }

  func testGivenClockMovedBackwards_WhenNext_ThenStillIncreases() {
    let first = ActiveSessionSequence.next(defaults: defaults, now: t0)
    let second = ActiveSessionSequence.next(defaults: defaults, now: t0.addingTimeInterval(-3600))
    XCTAssertGreaterThan(second, first)
  }

  func testGivenTimeHasPassed_WhenNext_ThenJumpsToCurrentMilliseconds() {
    _ = ActiveSessionSequence.next(defaults: defaults, now: t0)
    XCTAssertEqual(
      ActiveSessionSequence.next(defaults: defaults, now: t0.addingTimeInterval(2)),
      1_800_000_002_000)
  }
}
