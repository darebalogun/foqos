import CloudKit
import FamilyControls
import OSLog
import UIKit
import UserNotifications

/// iPad app glue: subscribes to CloudKit pushes, runs the sync engine on launch, foreground, KVS
/// change and silent push, and backs the receiver screen. Does nothing on iPhone.
@MainActor
final class IPadSyncController: ObservableObject {
  static let shared = IPadSyncController()

  private static let log = Logger(subsystem: "com.darebalogun.foqos", category: "IPadSync")

  @Published private(set) var catalog: IPadProfileCatalog?
  @Published private(set) var shieldedProfileId: UUID?
  @Published private(set) var lastResult: IPadSyncEngine.Result?
  @Published private(set) var lastSyncedAt: Date?
  @Published private(set) var notificationAccess: IPadNotificationAccess?

  private var engine: IPadSyncEngine?
  private var observers: [NSObjectProtocol] = []
  private let selections = IPadProfileSelectionStore.shared

  static var isReceiverDevice: Bool { UIDevice.current.userInterfaceIdiom == .pad }

  func start(application: UIApplication) {
    guard Self.isReceiverDevice else {
      IPadProfileCatalogPublisher.publishCurrent()
      return
    }
    guard engine == nil else { return }
    engine = IPadSyncEngine.liveReceiver()
    reloadShieldState()

    application.registerForRemoteNotifications()
    Task {
      await saveSubscription()
      await requestNotificationsIfNeeded()
    }

    let center = NotificationCenter.default
    observers.append(
      center.addObserver(
        forName: NSUbiquitousKeyValueStore.didChangeExternallyNotification,
        object: NSUbiquitousKeyValueStore.default, queue: .main
      ) { _ in
        Task { @MainActor in
          IPadSyncController.shared.reloadCatalog()
          await IPadSyncController.shared.sync(.kvsChange)
        }
      })
    observers.append(
      center.addObserver(
        forName: UIApplication.didBecomeActiveNotification, object: nil, queue: .main
      ) { _ in
        Task { @MainActor in
          let controller = IPadSyncController.shared
          controller.clearDeliveredSyncNotifications()
          await controller.refreshNotificationAccess()
          await controller.sync(.foreground)
        }
      })
    observers.append(
      center.addObserver(
        forName: UIApplication.didEnterBackgroundNotification, object: nil, queue: .main
      ) { _ in IPadSyncRefresh.schedule() })
    IPadSyncRefresh.schedule()
    NSUbiquitousKeyValueStore.default.synchronize()
    reloadCatalog()

    Task { await sync(.launch) }
  }

  /// Visible pushes are handled by the notification extension. While the app is open this also
  /// syncs, so the screen reflects what the extension applied.
  func handleForegroundNotification(userInfo: [AnyHashable: Any]) {
    guard engine != nil, IPadSyncPush.isActiveSessionPush(userInfo) else { return }
    Task { await sync(.push) }
  }

  func handlePush(userInfo: [AnyHashable: Any]) async -> UIBackgroundFetchResult {
    guard engine != nil, IPadSyncPush.isActiveSessionPush(userInfo) else { return .noData }
    return IPadSyncPush.fetchResult(for: await sync(.push))
  }

  @discardableResult
  func sync(_ trigger: IPadSyncEngine.Trigger, force: Bool = false) async -> IPadSyncEngine.Result {
    guard let engine else { return .noRecord }
    let result = await engine.sync(trigger, force: force)
    lastResult = result
    lastSyncedAt = Date()
    // Read back from the shared store: the notification extension may have changed the shield
    // while the app was suspended, and then this sync reports "unchanged".
    reloadShieldState()
    return result
  }

  private func reloadShieldState() {
    shieldedProfileId =
      IPadSyncDefaults.shared
      .map(UserDefaultsIPadSyncReceiverStore.init(defaults:))?.load()?.shieldedProfileId
  }

  func selection(for profileId: UUID) -> FamilyActivitySelection {
    selections?.selection(for: profileId) ?? FamilyActivitySelection()
  }

  func updateSelection(_ selection: FamilyActivitySelection, for profileId: UUID) {
    selections?.setSelection(selection, for: profileId)
    objectWillChange.send()
    Task { await sync(.selectionChanged, force: true) }
  }

  func reloadCatalog() {
    catalog = NSUbiquitousKeyValueStore.default.data(forKey: IPadProfileCatalog.storeKey)
      .flatMap(IPadProfileCatalog.decode)
  }

  // MARK: - Notifications

  /// Asks outright (not provisionally) the first time: the sync pushes are what wake the iPad
  /// while Foqos is closed.
  func requestNotificationsIfNeeded() async {
    let center = UNUserNotificationCenter.current()
    if IPadNotificationAccess(await center.notificationSettings().authorizationStatus) == .notAsked
    {
      _ = try? await center.requestAuthorization(options: [.alert])
    }
    await refreshNotificationAccess()
  }

  func refreshNotificationAccess() async {
    notificationAccess = IPadNotificationAccess(
      await UNUserNotificationCenter.current().notificationSettings().authorizationStatus)
  }

  func clearDeliveredSyncNotifications() {
    let center = UNUserNotificationCenter.current()
    center.getDeliveredNotifications { delivered in
      let identifiers = IPadSyncNotificationContent.identifiersToClear(
        delivered.map {
          (identifier: $0.request.identifier, threadIdentifier: $0.request.content.threadIdentifier)
        })
      guard !identifiers.isEmpty else { return }
      center.removeDeliveredNotifications(withIdentifiers: identifiers)
    }
  }

  private func saveSubscription() async {
    do {
      _ = try await CKContainer(identifier: ActiveSessionCloudError.containerIdentifier)
        .privateCloudDatabase
        .modifySubscriptions(saving: [IPadSyncPush.makeSubscription()], deleting: [])
    } catch {
      Self.log.error(
        "iPad sync subscription failed: \(String(describing: error), privacy: .public)")
    }
  }
}
