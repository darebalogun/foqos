import Darwin
import SwiftUI

@main
struct FoqosMacApp: App {
  @NSApplicationDelegateAdaptor(FoqosMacAppDelegate.self) private var appDelegate

  @StateObject private var controller: FoqosMacController
  @StateObject private var filterManager: FoqosFilterManager
  @StateObject private var onboardingController: FoqosOnboardingWindowController
  @StateObject private var updaterController: FoqosUpdaterController
  @StateObject private var appBlocker: AppBlocker
  @StateObject private var appBlockingWindowController: AppBlockingWindowController
  @StateObject private var loginItemController: LoginItemController

  init() {
    let appFields = [
      "version": Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "unknown",
      "build": Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "unknown",
      "macOS": ProcessInfo.processInfo.operatingSystemVersionString,
    ]
    MacDiagnostics.shared.record(
      "app.launched", "Foqos Mac launched; local diagnostics are active.", fields: appFields)
    MacDiagnostics.shared.updateState("app", fields: appFields)
    let loginItemController = LoginItemController()
    if loginItemController.prepareAtLaunch() {
      // The keep-running agent owns Foqos; this copy only started it.
      MacDiagnostics.shared.flush()
      exit(EXIT_SUCCESS)
    }
    let filterManager = FoqosFilterManager()
    let onboardingController = FoqosOnboardingWindowController(filterManager: filterManager)
    _filterManager = StateObject(wrappedValue: filterManager)
    let appBlocker = AppBlocker()
    _appBlocker = StateObject(wrappedValue: appBlocker)
    _appBlockingWindowController = StateObject(
      wrappedValue: AppBlockingWindowController(appBlocker: appBlocker))
    _loginItemController = StateObject(wrappedValue: loginItemController)
    let controller = FoqosMacController(filterManager: filterManager, appBlocker: appBlocker)
    _controller = StateObject(wrappedValue: controller)
    _onboardingController = StateObject(wrappedValue: onboardingController)
    _updaterController = StateObject(wrappedValue: FoqosUpdaterController())
    appDelegate.configure(
      filterManager: filterManager,
      onboardingController: onboardingController,
      controller: controller
    )

    #if DEBUG
      if CommandLine.arguments.contains("--reset-network-extension") {
        Task { @MainActor in
          filterManager.resetForDevelopment { result in
            switch result {
            case .success(let requiresRestart):
              if requiresRestart {
                print("Foqos reset is pending. Restart this Mac to finish removing the extension.")
              } else {
                print(
                  "Foqos filter configuration was removed and the system extension was deactivated."
                )
              }
              exit(EXIT_SUCCESS)
            case .failure(let error):
              fputs("Unable to reset Foqos: \(error.localizedDescription)\n", stderr)
              exit(EXIT_FAILURE)
            }
          }
        }
      }
    #endif
  }

  var body: some Scene {
    MenuBarExtra {
      MenuBarContentView()
        .environmentObject(controller)
        .environmentObject(filterManager)
        .environmentObject(onboardingController)
        .environmentObject(updaterController)
        .environmentObject(appBlocker)
        .environmentObject(appBlockingWindowController)
        .environmentObject(loginItemController)
    } label: {
      Label("Foqos", systemImage: menuBarSystemImage)
    }
    .menuBarExtraStyle(.window)
  }

  private var menuBarSystemImage: String {
    switch filterManager.status {
    case .approvalRequired, .disabled, .failed, .notConfigured, .requiresRestart:
      return "exclamationmark.triangle.fill"
    case .enabled:
      return controller.isBlocking || appBlocker.isBlocking ? "hourglass.circle.fill" : "hourglass"
    case .activatingExtension, .configuringFilter, .unknown:
      return "hourglass"
    }
  }
}
