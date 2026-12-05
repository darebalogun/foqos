import SwiftUI

struct MenuBarContentView: View {
  @EnvironmentObject private var controller: FoqosMacController
  @EnvironmentObject private var filterManager: FoqosFilterManager
  @EnvironmentObject private var onboardingController: FoqosOnboardingWindowController
  @EnvironmentObject private var updaterController: FoqosUpdaterController
  @EnvironmentObject private var appBlocker: AppBlocker
  @EnvironmentObject private var appBlockingWindowController: AppBlockingWindowController
  @EnvironmentObject private var loginItemController: LoginItemController

  var body: some View {
    VStack(alignment: .leading, spacing: 14) {
      statusHeader

      Divider()

      blockedDomainsSection

      blockedAppsSection

      Divider()

      footer

      actions
    }
    .padding(.horizontal, 16)
    .padding(.top, 16)
    .padding(.bottom, 8)
    .frame(width: 360)
    .onAppear {
      filterManager.refreshStatus()
      loginItemController.refresh()
    }
  }

  private var statusHeader: some View {
    HStack(alignment: .top, spacing: 10) {
      Image(systemName: controller.isBlocking ? "hourglass.circle.fill" : "hourglass.circle")
        .font(.title)
        .foregroundStyle(controller.isBlocking ? .blue : .secondary)

      VStack(alignment: .leading, spacing: 3) {
        Text(statusTitle)
          .font(.headline)

        Text(statusDetail)
          .font(.caption)
          .foregroundStyle(.secondary)

        if !controller.isICloudAvailable {
          Text("Sign in to iCloud to receive iPhone updates.")
            .font(.caption)
            .foregroundStyle(.orange)
        }
      }

      Spacer()
    }
  }

  private var blockedDomainsSection: some View {
    VStack(alignment: .leading, spacing: 8) {
      Text("Blocked Websites")
        .font(.subheadline.weight(.semibold))

      if controller.activeDomains.isEmpty {
        Text(emptyDomainMessage)
          .font(.caption)
          .foregroundStyle(.secondary)
      } else {
        ForEach(controller.activeDomains, id: \.self) { domain in
          Label(domain, systemImage: "globe")
            .lineLimit(1)
        }
      }
    }
  }

  private var activeBlockedApps: [BlockedApp] {
    guard controller.isSessionActive, let profileId = controller.syncedRecord?.profileId else {
      return []
    }
    return appBlocker.lists.apps(for: profileId).filter {
      appBlocker.blockedBundleIds.contains($0.bundleId.lowercased())
    }
  }

  private var blockedAppsSection: some View {
    VStack(alignment: .leading, spacing: 8) {
      Text("Blocked Apps")
        .font(.subheadline.weight(.semibold))

      if activeBlockedApps.isEmpty {
        Text("No blocked apps are active.")
          .font(.caption)
          .foregroundStyle(.secondary)
      } else {
        ForEach(activeBlockedApps, id: \.bundleId) { app in
          Label(app.name, systemImage: "app.badge.checkmark")
            .lineLimit(1)
        }
      }
    }
  }

  private var footer: some View {
    VStack(alignment: .leading, spacing: 12) {
      HStack(alignment: .top, spacing: 9) {
        Image(systemName: filterStatusSymbol)
          .foregroundStyle(filterStatusColor)
          .accessibilityHidden(true)

        VStack(alignment: .leading, spacing: 2) {
          Text(filterStatusTitle)
            .font(.caption.weight(.semibold))

          if filterManager.status != .enabled {
            Text(filterManager.statusText)
              .font(.caption2)
              .foregroundStyle(.secondary)
              .fixedSize(horizontal: false, vertical: true)
          }
        }

        Spacer(minLength: 8)

        if showsSetupButton {
          Button(setupButtonTitle) {
            onboardingController.show()
          }
        }
      }
    }
  }

  private var actions: some View {
    VStack(alignment: .leading, spacing: 0) {
      MenuActionItem(
        title: "Check for Updates",
        isEnabled: updaterController.isConfigured
      ) {
        updaterController.checkForUpdates()
      }
      .help(updaterHelpText)

      MenuActionItem(title: "Refresh State") {
        controller.refreshFromCloud()
        filterManager.refreshStatus()
      }
      .help("Refresh Foqos state")

      MenuActionItem(title: "Choose Blocked Apps…") {
        appBlockingWindowController.show()
      }
      .help("Choose apps on this Mac to quit while each profile is active")

      MenuActionItem(
        title: loginItemController.isEnabled
          ? "✓ Keep Foqos Running"
          : loginItemController.requiresApproval
            ? "Keep Foqos Running (Needs Approval)" : "Keep Foqos Running",
        isEnabled: !(loginItemController.isEnabled && controller.isSessionActive)
      ) {
        if loginItemController.requiresApproval {
          loginItemController.openLoginItemsSettings()
        } else {
          loginItemController.setEnabled(!loginItemController.isEnabled)
        }
      }
      .help(keepRunningHelpText)

      DiagnosticsExportButton(isMenuItem: true)

      MenuActionItem(title: "Quit Foqos", isEnabled: !controller.isSessionActive) {
        controller.quit()
      }
      .help(
        controller.isSessionActive
          ? "Foqos can't be quit during an active session. End it on your iPhone."
          : "Quit Foqos")
    }
    .padding(.horizontal, -8)
  }

  private var keepRunningHelpText: String {
    if loginItemController.isEnabled {
      return controller.isSessionActive
        ? "Can't be turned off during an active session."
        : "Opens Foqos at login and reopens it if it's force quit. Turning this off quits Foqos."
    }
    return "Open Foqos at login and reopen it if it's force quit, so blocking can't be skipped"
  }

  private var updaterHelpText: String {
    if updaterController.isConfigured {
      return "Check GitHub Releases for a newer version of Foqos"
    }

    return "The Sparkle appcast and signing key have not been configured yet"
  }

  private var statusTitle: String {
    if controller.isAllowModeActive {
      return "Allow mode isn't supported on Mac"
    }

    if controller.isBlocking {
      return "\(controller.syncedRecord?.profileName ?? "Foqos") is active"
    }

    switch controller.syncedRecord?.state {
    case .active:
      return "Profile has no explicit website rules"
    case .breakActive:
      return "Foqos break is active"
    case .paused:
      return "Foqos is paused"
    default:
      return "No active Foqos profile"
    }
  }

  private var statusDetail: String {
    guard let record = controller.syncedRecord else {
      return "Waiting for an iPhone update"
    }

    return "Updated \(record.updatedAt.formatted(date: .abbreviated, time: .shortened))"
  }

  private var filterStatusSymbol: String {
    switch filterManager.status {
    case .enabled:
      return "checkmark.circle.fill"
    case .failed:
      return "xmark.circle.fill"
    case .activatingExtension, .configuringFilter:
      return "arrow.triangle.2.circlepath.circle.fill"
    case .requiresRestart:
      return "arrow.clockwise.circle.fill"
    default:
      return "exclamationmark.circle.fill"
    }
  }

  private var filterStatusTitle: String {
    switch filterManager.status {
    case .activatingExtension:
      return "Installing website blocking"
    case .approvalRequired:
      return "Approval required"
    case .configuringFilter:
      return "Waiting for filter permission"
    case .disabled:
      return "Website blocking is off"
    case .enabled:
      return "Website blocking is ready"
    case .failed:
      return "Website blocking error"
    case .notConfigured:
      return "Website blocking needs setup"
    case .requiresRestart:
      return "Restart required"
    case .unknown:
      return "Checking website blocking"
    }
  }

  private var showsSetupButton: Bool {
    switch filterManager.status {
    case .approvalRequired, .disabled, .failed, .notConfigured:
      return true
    default:
      return false
    }
  }

  private var setupButtonTitle: String {
    switch filterManager.status {
    case .approvalRequired:
      return "Approve"
    case .disabled:
      return "Enable"
    default:
      return "Set Up"
    }
  }

  private var filterStatusColor: Color {
    switch filterManager.status {
    case .enabled:
      return .green
    case .failed:
      return .red
    case .activatingExtension, .configuringFilter:
      return .blue
    default:
      return .orange
    }
  }

  private var emptyDomainMessage: String {
    "No blocked websites are active."
  }
}

struct MenuActionItem: View {
  let title: String
  var isEnabled = true
  let action: () -> Void

  @State private var isHovered = false

  var body: some View {
    Button(action: action) {
      Text(title)
        .font(.callout)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 8)
        .padding(.vertical, 5)
        .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .foregroundStyle(foregroundColor)
    .background {
      RoundedRectangle(cornerRadius: 5, style: .continuous)
        .fill(isHovered && isEnabled ? Color.accentColor : Color.clear)
    }
    .contentShape(Rectangle())
    .disabled(!isEnabled)
    .onHover { isHovered = $0 }
  }

  private var foregroundColor: Color {
    if !isEnabled {
      return .secondary
    }

    return isHovered ? .white : .primary
  }
}

#Preview {
  let filterManager = FoqosFilterManager()
  let onboardingController = FoqosOnboardingWindowController(filterManager: filterManager)

  let appBlocker = AppBlocker()

  MenuBarContentView()
    .environmentObject(FoqosMacController(filterManager: filterManager, appBlocker: appBlocker))
    .environmentObject(filterManager)
    .environmentObject(appBlocker)
    .environmentObject(AppBlockingWindowController(appBlocker: appBlocker))
    .environmentObject(LoginItemController())
    .environmentObject(onboardingController)
    .environmentObject(FoqosUpdaterController())
}
