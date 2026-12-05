import Foundation

/// Links written to NFC tags and QR codes. The fork can't use foqos.app universal links (that domain's
/// apple-app-site-association names upstream's app), so tags point at a domain this fork controls.
/// Site source: Config/links-site.
enum FoqosLinks {
  static let host = "foqos-dare.vercel.app"

  /// Hosts accepted when scanning in-app. foqos.app stays so tags written by upstream still read.
  static let acceptedHosts: Set<String> = [host, "foqos.app"]

  static func profileLink(for profileId: UUID) -> String {
    "https://\(host)/profile/\(profileId.uuidString)"
  }

  static func isTagURL(_ url: URL) -> Bool {
    guard let components = URLComponents(url: url, resolvingAgainstBaseURL: false),
      components.scheme == "https", let host = components.host
    else { return false }
    return acceptedHosts.contains(host)
  }
}
