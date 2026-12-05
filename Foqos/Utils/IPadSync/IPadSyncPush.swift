import CloudKit
import UIKit

/// CloudKit push plumbing for the iPad receiver.
enum IPadSyncPush {
  /// Database-wide subscription: covers the FoqosSync zone without the iPad creating it, so the
  /// iPad stays receiver-only. It sends a visible, mutable alert because silent pushes proved
  /// unreliable; the notification service extension syncs and rewrites the text before delivery,
  /// whether the app is running, suspended or force-quit. Saving it under the same ID replaces the
  /// earlier silent subscription.
  static func makeSubscription() -> CKDatabaseSubscription {
    let subscription = CKDatabaseSubscription(
      subscriptionID: ActiveSessionCloudRecord.subscriptionID)
    let info = CKSubscription.NotificationInfo()
    info.title = IPadSyncNotificationContent.title
    info.alertBody = IPadSyncNotificationContent.placeholderBody
    info.shouldSendMutableContent = true
    subscription.notificationInfo = info
    return subscription
  }

  static func isActiveSessionPush(_ userInfo: [AnyHashable: Any]) -> Bool {
    if let notification = CKNotification(fromRemoteNotificationDictionary: userInfo) {
      return notification.subscriptionID == ActiveSessionCloudRecord.subscriptionID
    }
    // Database notifications carry the subscription ID under ck.met.sid.
    let metadata = (userInfo["ck"] as? [String: Any])?["met"] as? [String: Any]
    return metadata?["sid"] as? String == ActiveSessionCloudRecord.subscriptionID
  }

  static func fetchResult(for result: IPadSyncEngine.Result) -> UIBackgroundFetchResult {
    switch result {
    case .applied(.shielded), .applied(.lifted), .applied(.missingSelection):
      return .newData
    case .applied(.skippedStale), .applied(.unchanged), .noRecord:
      return .noData
    case .fetchFailed:
      return .failed
    }
  }
}
