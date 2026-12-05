import XCTest

final class MacDomainRulesTests: XCTestCase {
  func testGivenWWWDomain_WhenExpanded_ThenTheRootDomainIsBlocked() {
    let rules = FilterRules(
      isEnabled: true, domains: MacDomainRules.blockTargets(["www.youtube.com"]))
    XCTAssertEqual(rules.domains, ["youtube.com"])
    for host in ["youtube.com", "www.youtube.com", "m.youtube.com", "music.youtube.com"] {
      XCTAssertTrue(rules.shouldBlock(host), host)
    }
    XCTAssertFalse(rules.shouldBlock("notyoutube.com"))
  }

  func testGivenMixedCaseAndDuplicates_WhenExpanded_ThenTheyCollapse() {
    XCTAssertEqual(
      MacDomainRules.blockTargets(["WWW.Example.com", "example.com.", " www.news.example.org "]),
      ["example.com", "news.example.org"])
  }

  func testGivenOtherSubdomains_WhenExpanded_ThenTheyAreKept() {
    XCTAssertEqual(
      MacDomainRules.blockTargets(["m.reddit.com", "www2.example.com", "wwwexample.com"]),
      ["m.reddit.com", "www2.example.com", "wwwexample.com"])
  }

  func testGivenBareWWW_WhenExpanded_ThenItIsNotTurnedIntoABlockEverythingRule() {
    XCTAssertEqual(MacDomainRules.blockTargets(["www.", "www", ""]), ["www"])
  }
}
