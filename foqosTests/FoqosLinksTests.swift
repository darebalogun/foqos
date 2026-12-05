import XCTest

@testable import foqos

final class FoqosLinksTests: XCTestCase {
  func testGivenProfileID_WhenBuildingTagLink_ThenUsesForkDomain() {
    let id = UUID(uuidString: "52990B36-727A-40CA-9427-E26434984634")!
    XCTAssertEqual(
      FoqosLinks.profileLink(for: id),
      "https://foqos-dare.vercel.app/profile/52990B36-727A-40CA-9427-E26434984634")
  }

  func testGivenForkDomainURL_WhenCheckingTagURL_ThenAccepted() {
    XCTAssertTrue(FoqosLinks.isTagURL(URL(string: "https://foqos-dare.vercel.app/profile/abc")!))
  }

  func testGivenLegacyDomainURL_WhenCheckingTagURL_ThenAcceptedSoOldTagsStillScanInApp() {
    XCTAssertTrue(FoqosLinks.isTagURL(URL(string: "https://foqos.app/profile/abc")!))
  }

  func testGivenOtherHostOrInsecureScheme_WhenCheckingTagURL_ThenRejected() {
    XCTAssertFalse(FoqosLinks.isTagURL(URL(string: "https://example.com/profile/abc")!))
    XCTAssertFalse(FoqosLinks.isTagURL(URL(string: "http://foqos-dare.vercel.app/profile/abc")!))
    XCTAssertFalse(FoqosLinks.isTagURL(URL(string: "https://evil-foqos.app/profile/abc")!))
  }
}
