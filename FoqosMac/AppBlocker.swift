import AppKit
import Foundation

/// Quits apps from the active profile's per-Mac list while a synced session is active.
/// Receiver only: it reacts to the synced record and never changes session state.
@MainActor
final class AppBlocker: ObservableObject {
  @Published private(set) var lists: AppBlockLists
  @Published private(set) var blockedBundleIds: Set<String> = []

  private let defaults: UserDefaults
  private let workspace = NSWorkspace.shared
  private let diagnostics = MacDiagnostics.shared
  private var observers: [NSObjectProtocol] = []
  private var lastRecord: ActiveProfileSyncRecord?
  private var pendingForceQuit: Set<pid_t> = []

  /// How long an app gets to quit normally before it is force quit.
  private let forceQuitDelay: Duration = .seconds(4)

  var isBlocking: Bool { !blockedBundleIds.isEmpty }

  init(defaults: UserDefaults = .standard) {
    self.defaults = defaults
    self.lists = AppBlockLists.decode(defaults.data(forKey: AppBlockLists.defaultsKey))
    startObserving()
  }

  deinit {
    for observer in observers {
      NSWorkspace.shared.notificationCenter.removeObserver(observer)
    }
  }

  /// Called whenever the synced record is re-read, including when it is missing or unreadable.
  func apply(record: ActiveProfileSyncRecord?) {
    lastRecord = record
    if let id = record?.profileId, let name = record?.profileName {
      var updated = lists
      updated.rememberProfile(id: id, name: name)
      if updated != lists {
        save(updated)
      }
    }
    recompute(trigger: "record")
  }

  func setApps(_ apps: [BlockedApp], for profileId: UUID) {
    var updated = lists
    updated.setApps(apps, for: profileId)
    save(updated)
    recompute(trigger: "list_changed")
  }

  private func save(_ updated: AppBlockLists) {
    lists = updated
    if let data = try? JSONEncoder().encode(updated) {
      defaults.set(data, forKey: AppBlockLists.defaultsKey)
    }
  }

  private func recompute(trigger: String) {
    let blocked = AppBlockPolicy.blockedBundleIds(record: lastRecord, lists: lists)
    let changed = blocked != blockedBundleIds
    blockedBundleIds = blocked
    if changed {
      // Counts only: app names and bundle IDs stay out of diagnostics.
      let fields = ["trigger": trigger, "blockedAppCount": String(blocked.count)]
      diagnostics.record(
        "apps.rules_selected", "Selected the apps to block for the synced profile.",
        fields: fields)
      diagnostics.updateState("apps", fields: fields)
    }
    enforceOnRunningApps()
  }

  private func enforceOnRunningApps() {
    guard isBlocking else {
      return
    }
    for app in workspace.runningApplications {
      block(app, reason: "already_running")
    }
  }

  private func startObserving() {
    let center = workspace.notificationCenter
    for name in [
      NSWorkspace.didLaunchApplicationNotification,
      NSWorkspace.didActivateApplicationNotification,
      NSWorkspace.didUnhideApplicationNotification,
    ] {
      observers.append(
        center.addObserver(forName: name, object: nil, queue: .main) { [weak self] note in
          let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
          let reason =
            name == NSWorkspace.didLaunchApplicationNotification ? "launched" : "activated"
          Task { @MainActor in
            guard let self, let app else { return }
            self.block(app, reason: reason)
          }
        })
    }
  }

  private func block(_ app: NSRunningApplication, reason: String) {
    guard AppBlockPolicy.shouldBlock(bundleId: app.bundleIdentifier, in: blockedBundleIds),
      !app.isTerminated
    else {
      return
    }

    let pid = app.processIdentifier
    let requested = app.terminate()
    diagnostics.record(
      "apps.quit_requested", "Asked a blocked app to quit.",
      level: requested ? .info : .warning,
      fields: ["reason": reason, "accepted": String(requested)])

    guard pendingForceQuit.insert(pid).inserted else {
      return
    }
    Task { @MainActor [weak self, forceQuitDelay] in
      try? await Task.sleep(for: forceQuitDelay)
      guard let self else { return }
      self.pendingForceQuit.remove(pid)
      // Re-check: the session may have ended, or the app may have quit, in the meantime.
      guard !app.isTerminated,
        AppBlockPolicy.shouldBlock(bundleId: app.bundleIdentifier, in: self.blockedBundleIds)
      else {
        return
      }
      let forced = app.forceTerminate()
      self.diagnostics.record(
        "apps.force_quit", "A blocked app did not quit in time and was force quit.",
        level: forced ? .info : .error, fields: ["accepted": String(forced)])
    }
  }
}
