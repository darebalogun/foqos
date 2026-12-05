import Foundation
import OSLog
import UserNotifications

/// iPad receiver: a visible CloudKit push for the ActiveSession record wakes this extension even
/// when the app is suspended or force-quit. It runs the same sync the app runs (fetch the record,
/// apply or lift the shield from the iPad's own picks) and rewrites the alert into a quiet
/// Notification Center entry. It never publishes and never ends a session.
final class NotificationService: UNNotificationServiceExtension {
  private static let log = Logger(
    subsystem: "com.darebalogun.foqos", category: "IPadSyncNotificationService")

  private let lock = NSLock()
  private var contentHandler: ((UNNotificationContent) -> Void)?
  private var content: UNMutableNotificationContent?

  override func didReceive(
    _ request: UNNotificationRequest,
    withContentHandler contentHandler: @escaping (UNNotificationContent) -> Void
  ) {
    let content =
      (request.content.mutableCopy() as? UNMutableNotificationContent)
      ?? UNMutableNotificationContent()
    lock.withLock {
      self.contentHandler = contentHandler
      self.content = content
    }

    let userInfo = request.content.userInfo
    Task {
      let store = IPadSyncDefaults.shared.map(UserDefaultsIPadSyncReceiverStore.init(defaults:))
      let result = await IPadSyncNotificationHandler.content(
        for: userInfo, engine: IPadSyncEngine.liveReceiver(), store: store)
      finish(with: result)
    }
  }

  override func serviceExtensionTimeWillExpire() {
    Self.log.error("iPad sync extension ran out of time")
    finish(with: .make(for: .fetchFailed, isShielding: false))
  }

  /// Delivers once; a late sync after the time limit is ignored.
  private func finish(with result: IPadSyncNotificationContent?) {
    let pending: (((UNNotificationContent) -> Void), UNMutableNotificationContent)? =
      lock.withLock {
        guard let contentHandler, let content else { return nil }
        self.contentHandler = nil
        self.content = nil
        return (contentHandler, content)
      }
    guard let (contentHandler, content) = pending else { return }
    result?.apply(to: content)
    contentHandler(content)
  }
}
