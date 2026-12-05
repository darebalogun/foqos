import Foundation
import ServiceManagement

/// Keeps Foqos registered as a login item so blocking resumes after a restart.
@MainActor
final class LoginItemController: ObservableObject {
  private static let autoRegisteredKey = "loginItemAutoRegistered"

  @Published private(set) var status: SMAppService.Status

  private let service = SMAppService.mainApp
  private let defaults: UserDefaults

  var isEnabled: Bool { status == .enabled }
  var requiresApproval: Bool { status == .requiresApproval }

  init(defaults: UserDefaults = .standard) {
    self.defaults = defaults
    self.status = SMAppService.mainApp.status
  }

  /// Turns launch at login on once, the first time this version runs. After that the
  /// user's choice in the menu wins.
  func registerOnFirstLaunch() {
    guard !defaults.bool(forKey: Self.autoRegisteredKey) else {
      refresh()
      return
    }
    defaults.set(true, forKey: Self.autoRegisteredKey)
    setEnabled(true)
  }

  func setEnabled(_ enabled: Bool) {
    do {
      if enabled {
        try service.register()
      } else {
        try service.unregister()
      }
      MacDiagnostics.shared.record(
        "login_item.changed", "Updated launch at login.", fields: ["enabled": String(enabled)])
    } catch {
      MacDiagnostics.shared.record(
        "login_item.failed", "Could not update launch at login.", level: .error,
        fields: MacDiagnostics.errorFields(error).merging(["enabled": String(enabled)]) { _, new in
          new
        })
    }
    refresh()
  }

  func refresh() {
    status = service.status
  }

  func openLoginItemsSettings() {
    SMAppService.openSystemSettingsLoginItems()
  }
}
