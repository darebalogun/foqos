import AppKit
import Foundation
import ServiceManagement

/// Keeps Foqos running: a launchd agent starts it at login and relaunches it if it crashes or
/// is killed, so app blocking can't be stopped by force quitting it.
@MainActor
final class LoginItemController: ObservableObject {
  private static let autoRegisteredKey = "keepRunningAgentAutoRegistered"

  @Published private(set) var status: SMAppService.Status

  private let service = SMAppService.agent(plistName: KeepRunningPolicy.agentPlistName)
  private let defaults: UserDefaults
  let launchedByAgent = KeepRunningPolicy.isLaunchedByAgent(
    environment: ProcessInfo.processInfo.environment)

  var isEnabled: Bool { status == .enabled }
  var requiresApproval: Bool { status == .requiresApproval }

  init(defaults: UserDefaults = .standard) {
    self.defaults = defaults
    self.status = .notRegistered
    refresh()
  }

  /// Runs before any other setup. Returns true when this copy should exit because the
  /// agent-owned instance runs Foqos instead.
  func prepareAtLaunch() -> Bool {
    // Earlier builds of this branch used a plain login item; the agent replaces it.
    if SMAppService.mainApp.status == .enabled {
      try? SMAppService.mainApp.unregister()
    }
    if !defaults.bool(forKey: Self.autoRegisteredKey) {
      defaults.set(true, forKey: Self.autoRegisteredKey)
      register()
    }
    refresh()

    let role = KeepRunningPolicy.launchRole(
      launchedByAgent: launchedByAgent, agentEnabled: isEnabled)
    MacDiagnostics.shared.record(
      "keep_running.launch", "Checked whether the keep-running agent owns Foqos.",
      fields: [
        "launchedByAgent": String(launchedByAgent), "agentEnabled": String(isEnabled),
        "role": role == .run ? "run" : "hand_off",
      ])
    guard role == .handOffToAgent else {
      return false
    }
    // Fail open: if launchd can't start the agent, keep this copy running.
    return kickstartAgent()
  }

  func setEnabled(_ enabled: Bool) {
    if enabled {
      register()
      refresh()
      // The agent has started its own instance; this copy steps aside.
      if isEnabled, !launchedByAgent {
        NSApplication.shared.terminate(nil)
      }
    } else {
      // When this instance belongs to the agent, launchd ends it as the agent is removed.
      do {
        try service.unregister()
        record("keep_running.disabled", enabled: false)
      } catch {
        record("keep_running.failed", enabled: false, error: error)
      }
      refresh()
    }
  }

  func refresh() {
    status = service.status
  }

  func openLoginItemsSettings() {
    SMAppService.openSystemSettingsLoginItems()
  }

  private func register() {
    do {
      try service.register()
      record("keep_running.enabled", enabled: true)
    } catch {
      record("keep_running.failed", enabled: true, error: error)
    }
  }

  private func kickstartAgent() -> Bool {
    let process = Process()
    process.executableURL = URL(fileURLWithPath: "/bin/launchctl")
    process.arguments = ["kickstart", "gui/\(getuid())/\(KeepRunningPolicy.agentLabel)"]
    do {
      try process.run()
      process.waitUntilExit()
    } catch {
      record("keep_running.kickstart_failed", enabled: true, error: error)
      return false
    }
    let succeeded = process.terminationStatus == 0
    MacDiagnostics.shared.record(
      "keep_running.kickstart", "Asked launchd to start the keep-running agent.",
      level: succeeded ? .info : .warning,
      fields: ["exitStatus": String(process.terminationStatus)])
    return succeeded
  }

  private func record(_ event: String, enabled: Bool, error: Error? = nil) {
    var fields = ["enabled": String(enabled)]
    if let error {
      fields.merge(MacDiagnostics.errorFields(error)) { _, new in new }
    }
    MacDiagnostics.shared.record(
      event, error == nil ? "Updated the keep-running agent." : "Keep-running agent change failed.",
      level: error == nil ? .info : .error, fields: fields)
  }
}
