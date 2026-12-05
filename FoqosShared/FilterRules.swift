import Foundation

struct FilterRules: Codable, Equatable {
  static let vendorConfigurationKey = "filterRules"
  static let disabled = FilterRules(isEnabled: false, domains: [])

  let isEnabled: Bool
  let domains: [String]

  init(isEnabled: Bool, domains: [String]) {
    let normalizedDomains = Self.normalize(domains)

    self.isEnabled = isEnabled && !normalizedDomains.isEmpty
    self.domains = normalizedDomains
  }

  func shouldBlock(_ hostname: String) -> Bool {
    guard let normalizedHostname = Self.normalize(hostname) else {
      return false
    }

    return domains.contains {
      normalizedHostname == $0 || normalizedHostname.hasSuffix(".\($0)")
    }
  }

  static func normalize(_ domains: [String]) -> [String] {
    Array(Set(domains.compactMap(normalize))).sorted()
  }

  /// Lowercases, keeps only the host of a pasted URL, drops trailing dots, and drops a leading
  /// "www." so a rule for www.youtube.com also covers youtube.com and its other subdomains.
  static func normalize(_ domain: String) -> String? {
    var normalized = domain.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()

    if let scheme = normalized.range(of: "://") {
      normalized = String(normalized[scheme.upperBound...])
    }
    if let end = normalized.firstIndex(where: { "/?#:".contains($0) }) {
      normalized = String(normalized[..<end])
    }
    while normalized.hasSuffix(".") {
      normalized.removeLast()
    }
    if normalized.hasPrefix("www."), normalized.count > 4 {
      normalized.removeFirst(4)
    }

    return normalized.isEmpty ? nil : normalized
  }
}
