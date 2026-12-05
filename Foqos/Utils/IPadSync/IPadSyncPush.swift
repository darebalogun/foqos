import CloudKit
import UIKit

/// CloudKit push plumbing for the iPad receiver.
enum IPadSyncPush {
  /// Database-wide silent subscription: covers the FoqosSync zone without the iPad creating it,
  /// so the iPad stays receiver-only.
  static func makeSubscription() -> CKDatabaseSubscription {
    let subscription = CKDatabaseSubscription(
      subscriptionID: ActiveSessionCloudRecord.subscriptionID)
    let info = CKSubscription.NotificationInfo()
    info.shouldSendContentAvailable = true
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
