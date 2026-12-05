import XCTest

@testable import foqos

final class WebsiteSyncHelpersTests: XCTestCase {
  // MARK: - Domain normalisation (shared by the Mac filter and the sync records)

  func testGivenWwwDomain_WhenNormalized_ThenBareDomainCoversIt() {
    XCTAssertEqual(FilterRules.normalize(["www.youtube.com"]), ["youtube.com"])
    XCTAssertEqual(FilterRules.normalize(["www.youtube.com", "youtube.com"]), ["youtube.com"])
  }

  func testGivenPastedURL_WhenNormalized_ThenOnlyTheHostRemains() {
    XCTAssertEqual(
      FilterRules.normalize(["https://www.YouTube.com/watch?v=1", "http://reddit.com/"]),
      ["reddit.com", "youtube.com"])
  }

  func testGivenOtherSubdomainsAndEdgeCases_WhenNormalized_ThenKept() {
    XCTAssertEqual(FilterRules.normalize(["m.youtube.com"]), ["m.youtube.com"])
    XCTAssertEqual(FilterRules.normalize(["wwwexample.com"]), ["wwwexample.com"])
    XCTAssertEqual(FilterRules.normalize(["www."]), ["www"])
    XCTAssertEqual(FilterRules.normalize(["  "]), [])
  }

  func testGivenWwwRule_WhenCheckingHosts_ThenBareAndSubdomainsAreBlocked() {
    let rules = FilterRules(isEnabled: true, domains: ["www.youtube.com"])
    XCTAssertTrue(rules.shouldBlock("youtube.com"))
    XCTAssertTrue(rules.shouldBlock("www.youtube.com"))
    XCTAssertTrue(rules.shouldBlock("m.youtube.com"))
    XCTAssertFalse(rules.shouldBlock("notyoutube.com"))
  }

  // MARK: - Picker hint

  func testGivenPickerWebsitesAndMacSync_WhenBuildingHint_ThenExplainsTheyStayOffTheMac() {
    XCTAssertEqual(
      PickerWebsiteHint.text(pickedWebsiteCount: 9, macSync: true),
      "9 websites picked here block only on iPhone and iPad. Add them under Blocked Domains to block them on your Mac too."
    )
    XCTAssertEqual(
      PickerWebsiteHint.text(pickedWebsiteCount: 1, macSync: true),
      "1 website picked here blocks only on iPhone and iPad. Add it under Blocked Domains to block it on your Mac too."
    )
  }

  func testGivenNoMacSyncOrNoPickerWebsites_WhenBuildingHint_ThenNone() {
    XCTAssertNil(PickerWebsiteHint.text(pickedWebsiteCount: 9, macSync: false))
    XCTAssertNil(PickerWebsiteHint.text(pickedWebsiteCount: 0, macSync: true))
  }

  // MARK: - Common sites

  func testGivenExistingDomains_WhenSuggesting_ThenSkipsSitesAlreadyCovered() {
    let suggestions = CommonSites.suggestions(excluding: ["www.youtube.com", "Reddit.com"])
    XCTAssertFalse(suggestions.contains("youtube.com"))
    XCTAssertFalse(suggestions.contains("reddit.com"))
    XCTAssertTrue(suggestions.contains("instagram.com"))
  }

  func testGivenCommonSites_WhenRead_ThenAlreadyNormalizedAndUnique() {
    XCTAssertEqual(FilterRules.normalize(CommonSites.all), CommonSites.all.sorted())
  }

  func testGivenSite_WhenAdding_ThenAppendsNormalizedOnce() {
    XCTAssertEqual(CommonSites.adding("youtube.com", to: ["x.com"]), ["x.com", "youtube.com"])
    XCTAssertEqual(CommonSites.adding("youtube.com", to: ["www.youtube.com"]), ["www.youtube.com"])
  }
}
