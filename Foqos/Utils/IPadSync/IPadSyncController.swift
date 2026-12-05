import CloudKit
import OSLog
import UIKit

/// iPad app glue: subscribes to CloudKit pushes and runs the sync engine on launch, foreground,
/// KVS change and silent push. Does nothing on iPhone.
@MainActor
final class IPadSyncController {
  static let shared = IPadSyncController()

  private static let log = Logger(subsystem: "com.darebalogun.foqos", category: "IPadSync")

  private var engine: IPadSyncEngine?
  private var observers: [NSObjectProtocol] = []

  static var isReceiverDevice: Bool { UIDevice.current.userInterfaceIdiom == .pad }

  func start(application: UIApplication) {
    guard Self.isReceiverDevice, engine == nil else { return }
    // There is no per-profile iPad app selection yet, so every shield reports missingSelection.
    engine = IPadSyncEngine.live(selection: { _ in nil })

    application.registerForRemoteNotifications()
    Task { await saveSubscription() }

    let center = NotificationCenter.default
    observers.append(
      center.addObserver(
        forName: NSUbiquitousKeyValueStore.didChangeExternallyNotification,
        object: NSUbiquitousKeyValueStore.default, queue: .main
      ) { _ in
        Task { @MainActor in await IPadSyncController.shared.sync(.kvsChange) }
      })
    observers.append(
      center.addObserver(
        forName: UIApplication.didBecomeActiveNotification, object: nil, queue: .main
      ) { _ in
        Task { @MainActor in await IPadSyncController.shared.sync(.foreground) }
      })
    NSUbiquitousKeyValueStore.default.synchronize()

    Task { await sync(.launch) }
  }

  func handlePush(userInfo: [AnyHashable: Any]) async -> UIBackgroundFetchResult {
    guard engine != nil, IPadSyncPush.isActiveSessionPush(userInfo) else { return .noData }
    return IPadSyncPush.fetchResult(for: await sync(.push))
  }

  @discardableResult
  func sync(_ trigger: IPadSyncEngine.Trigger) async -> IPadSyncEngine.Result {
    guard let engine else { return .noRecord }
    return await engine.sync(trigger)
  }

  private func saveSubscription() async {
    do {
      _ = try await CKContainer(identifier: ActiveSessionCloudPublisher.containerIdentifier)
        .privateCloudDatabase
        .modifySubscriptions(saving: [IPadSyncPush.makeSubscription()], deleting: [])
    } catch {
      Self.log.error(
        "iPad sync subscription failed: \(String(describing: error), privacy: .public)")
    }
  }
}
