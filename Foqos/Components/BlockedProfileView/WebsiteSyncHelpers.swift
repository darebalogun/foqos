import Foundation

/// Websites picked in Apple's picker are opaque tokens (checked on Dare's real picks, 2026-12-05),
/// so they can't reach the Mac. This hint says so when Mac sync is on.
enum PickerWebsiteHint {
  static func text(pickedWebsiteCount count: Int, macSync: Bool) -> String? {
    guard macSync, count > 0 else { return nil }
    if count == 1 {
      return
        "1 website picked here blocks only on iPhone and iPad. Add it under Blocked Domains to block it on your Mac too."
    }
    return
      "\(count) websites picked here block only on iPhone and iPad. Add them under Blocked Domains to block them on your Mac too."
  }
}

/// One-tap common sites that become typed Blocked Domains, which reach every device.
enum CommonSites {
  static let all = [
    "youtube.com", "instagram.com", "tiktok.com", "x.com", "reddit.com", "facebook.com",
    "netflix.com", "twitch.tv", "linkedin.com", "pinterest.com", "news.ycombinator.com",
    "threads.net",
  ]

  static func suggestions(excluding domains: [String]) -> [String] {
    let covered = Set(FilterRules.normalize(domains))
    return all.filter { !covered.contains($0) }
  }

  static func adding(_ site: String, to domains: [String]) -> [String] {
    guard let normalized = FilterRules.normalize(site),
      !FilterRules.normalize(domains).contains(normalized)
    else { return domains }
    return domains + [normalized]
  }
}
