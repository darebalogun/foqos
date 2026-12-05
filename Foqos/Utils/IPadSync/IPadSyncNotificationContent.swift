import Foundation
import UserNotifications

/// What the iPad's quiet Notification Center entry says after a sync push. A visible push can't be
/// dropped, so when nothing changed it reports the shield that is in place.
struct IPadSyncNotificationContent: Equatable {
  static let title = "Foqos"
  static let threadIdentifier = "foqos-sync"
  /// Placeholder the subscription sends; the extension replaces it before delivery.
  static let placeholderBody = "Checking for changes"

  let body: String

  static func make(for result: IPadSyncEngine.Result, isShielding: Bool) -> Self {
    switch result {
    case .applied(.shielded):
      return Self(body: "Blocking apps")
    case .applied(.lifted):
      return Self(body: "Apps unblocked")
    case .applied(.missingSelection):
      return Self(body: "A session started, but no apps are picked on this iPad")
    case .applied(.unchanged), .applied(.skippedStale), .noRecord:
      return Self(body: isShielding ? "Blocking apps" : "Apps unblocked")
    case .fetchFailed:
      return Self(body: "Couldn't check iCloud")
    }
  }

  func apply(to content: UNMutableNotificationContent) {
    content.title = Self.title
    content.subtitle = ""
    content.body = body
    content.threadIdentifier = Self.threadIdentifier
    content.interruptionLevel = .passive
    content.relevanceScore = 0
    content.sound = nil
  }

  /// Sync entries pile up one per lock or unlock; the app clears them when it opens. Blocking
  /// warnings and other notifications are left alone.
  static func identifiersToClear(
    _ delivered: [(identifier: String, threadIdentifier: String)]
  ) -> [String] {
    delivered.filter { $0.threadIdentifier == threadIdentifier }.map(\.identifier)
  }
}

/// Whether the iPad can show the visible sync pushes that wake the notification extension. When
/// they're off, the iPad only syncs while Foqos is open.
enum IPadNotificationAccess: Equatable {
  case notAsked
  case allowed
  case off

  init(_ status: UNAuthorizationStatus) {
    switch status {
    case .notDetermined: self = .notAsked
    case .authorized, .provisional, .ephemeral: self = .allowed
    case .denied: self = .off
    @unknown default: self = .off
    }
  }
}

/// Core of the iPad's notification service extension: runs the same sync the app runs and says
/// what happened. Returns nil for pushes that aren't ours, which are delivered unchanged.
enum IPadSyncNotificationHandler {
  static func content(
    for userInfo: [AnyHashable: Any],
    engine: IPadSyncEngine?,
    store: IPadSyncReceiverStore?
  ) async -> IPadSyncNotificationContent? {
    guard IPadSyncPush.isActiveSessionPush(userInfo) else { return nil }
    guard let engine else { return .make(for: .fetchFailed, isShielding: false) }
    let result = await engine.sync(.notificationExtension)
    return .make(for: result, isShielding: store?.load()?.shieldedProfileId != nil)
  }
}
