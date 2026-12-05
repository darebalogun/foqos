import Foundation
import OSLog
import UIKit

/// The list of iPad-sync profiles the iPhone shares through KVS so the iPad can offer an app
/// picker per profile. Names and IDs only: no selections, tokens or domains.
struct IPadProfileCatalog: Codable, Equatable {
  struct Entry: Codable, Equatable, Identifiable {
    let profileId: UUID
    let name: String

    var id: UUID { profileId }
  }

  static let storeKey = "ipadProfileCatalog"

  let profiles: [Entry]
  let updatedAt: Date

  static func make(from snapshots: [SharedData.ProfileSnapshot], now: Date) -> IPadProfileCatalog {
    let entries =
      snapshots
      .filter { $0.enableIPadSync == true }
      .sorted { ($0.order, $0.name) < ($1.order, $1.name) }
      .map { Entry(profileId: $0.id, name: $0.name) }
    return IPadProfileCatalog(profiles: entries, updatedAt: now)
  }

  static func decode(_ data: Data) -> IPadProfileCatalog? {
    try? JSONDecoder().decode(IPadProfileCatalog.self, from: data)
  }

  /// Avoids rewriting KVS when only the timestamp would change.
  static func needsPublish(_ candidate: IPadProfileCatalog, current: IPadProfileCatalog?) -> Bool {
    candidate.profiles != current?.profiles
  }
}

/// iPhone side: keeps the catalog in KVS current. Never runs on the iPad.
enum IPadProfileCatalogPublisher {
  private static let log = Logger(
    subsystem: "com.darebalogun.foqos", category: "IPadProfileCatalog")

  static func publishCurrent() {
    guard UIDevice.current.userInterfaceIdiom != .pad else { return }
    let store = NSUbiquitousKeyValueStore.default
    let candidate = IPadProfileCatalog.make(
      from: Array(SharedData.profileSnapshots.values), now: Date())
    let current = store.data(forKey: IPadProfileCatalog.storeKey).flatMap(IPadProfileCatalog.decode)
    guard IPadProfileCatalog.needsPublish(candidate, current: current),
      let data = try? JSONEncoder().encode(candidate)
    else { return }
    store.set(data, forKey: IPadProfileCatalog.storeKey)
    store.synchronize()
    log.info("Published iPad profile catalog with \(candidate.profiles.count) profiles")
  }
}
