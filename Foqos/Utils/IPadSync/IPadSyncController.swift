import CloudKit
import FamilyControls
import OSLog
import UIKit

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

  private var engine: IPadSyncEngine?
  private var observers: [NSObjectProtocol] = []
  private let selections = IPadProfileSelectionStore.shared

  static var isReceiverDevice: Bool { UIDevice.current.userInterfaceIdiom == .pad }

  func start(application: UIApplication) {
    guard Self.isReceiverDevice else {
      IPadProfileCatalogPublisher.publishCurrent()
      return
    }
    guard engine == nil, let selections else { return }
    engine = IPadSyncEngine.live(selection: { selections.selection(for: $0) })
    shieldedProfileId =
      ActiveSessionSequence.sharedDefaults
      .map(UserDefaultsIPadSyncReceiverStore.init(defaults:))?.load()?.shieldedProfileId

    application.registerForRemoteNotifications()
    Task { await saveSubscription() }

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
        Task { @MainActor in await IPadSyncController.shared.sync(.foreground) }
      })
    NSUbiquitousKeyValueStore.default.synchronize()
    reloadCatalog()

    Task { await sync(.launch) }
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
    switch result {
    case .applied(.shielded(let profileId)): shieldedProfileId = profileId
    case .applied(.lifted), .applied(.missingSelection): shieldedProfileId = nil
    default: break
    }
    return result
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
