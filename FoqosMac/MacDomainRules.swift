import Foundation

/// Mac-side widening of synced website rules. A typed `www.example.com` is treated as
/// `example.com`, so the bare domain and its other subdomains (`m.`, `music.`) are blocked
/// too. The synced record is unchanged; this only affects what this Mac's filter enforces.
enum MacDomainRules {
  static func blockTargets(_ domains: [String]) -> [String] {
    FilterRules.normalize(
      FilterRules.normalize(domains).map { domain in
        let root = domain.dropFirst("www.".count)
        guard domain.hasPrefix("www."), root.contains(".") else {
          return domain
        }
        return String(root)
      })
  }
}
