import AppKit
import SwiftUI
import UniformTypeIdentifiers

@MainActor
final class AppBlockingWindowController: ObservableObject {
  private let appBlocker: AppBlocker
  private var windowController: NSWindowController?

  init(appBlocker: AppBlocker) {
    self.appBlocker = appBlocker
  }

  func show() {
    if let window = windowController?.window {
      window.makeKeyAndOrderFront(nil)
      NSApplication.shared.activate(ignoringOtherApps: true)
      return
    }

    let hostingController = NSHostingController(
      rootView: AppBlockingView().environmentObject(appBlocker))
    let window = NSWindow(
      contentRect: NSRect(x: 0, y: 0, width: 460, height: 480),
      styleMask: [.titled, .closable, .miniaturizable, .resizable],
      backing: .buffered,
      defer: false
    )
    window.title = "Blocked Apps"
    window.isReleasedWhenClosed = false
    window.contentMinSize = NSSize(width: 400, height: 360)
    window.contentViewController = hostingController
    window.center()

    let windowController = NSWindowController(window: window)
    self.windowController = windowController
    windowController.showWindow(nil)
    window.makeKeyAndOrderFront(nil)
    NSApplication.shared.activate(ignoringOtherApps: true)
  }
}

struct AppBlockingView: View {
  @EnvironmentObject private var appBlocker: AppBlocker
  @State private var selectedProfileId: UUID?

  var body: some View {
    VStack(alignment: .leading, spacing: 12) {
      Text(
        "Choose apps on this Mac to quit while a profile is active. Lists stay on this Mac and aren't synced."
      )
      .font(.callout)
      .foregroundStyle(.secondary)
      .fixedSize(horizontal: false, vertical: true)

      if appBlocker.lists.profiles.isEmpty {
        emptyState
      } else {
        Picker("Profile", selection: $selectedProfileId) {
          ForEach(appBlocker.lists.profiles, id: \.profileId) { profile in
            Text(profile.profileName).tag(Optional(profile.profileId))
          }
        }

        if let profileId = selectedProfileId {
          appList(for: profileId)
        }
      }
    }
    .padding(20)
    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    .onAppear(perform: selectDefaultProfile)
    .onChange(of: appBlocker.lists.profiles.count) { selectDefaultProfile() }
  }

  private var emptyState: some View {
    VStack(alignment: .leading, spacing: 6) {
      Text("No profiles yet")
        .font(.headline)
      Text(
        "Start a session on your iPhone for a profile with Mac sync turned on. It appears here once this Mac receives it."
      )
      .font(.callout)
      .foregroundStyle(.secondary)
      .fixedSize(horizontal: false, vertical: true)
    }
  }

  private func appList(for profileId: UUID) -> some View {
    let apps = appBlocker.lists.apps(for: profileId)
    return VStack(alignment: .leading, spacing: 8) {
      List {
        if apps.isEmpty {
          Text("No apps blocked for this profile.")
            .foregroundStyle(.secondary)
        }
        ForEach(apps, id: \.bundleId) { app in
          HStack {
            Image(nsImage: icon(for: app.bundleId))
              .resizable()
              .frame(width: 20, height: 20)
            Text(app.name)
            Spacer()
            Button {
              appBlocker.setApps(apps.filter { $0 != app }, for: profileId)
            } label: {
              Image(systemName: "minus.circle.fill")
            }
            .buttonStyle(.borderless)
            .help("Stop blocking \(app.name)")
          }
        }
      }
      .listStyle(.bordered(alternatesRowBackgrounds: true))

      HStack {
        Button("Add Apps…") { addApps(to: profileId, existing: apps) }
        Spacer()
        Text("Finder, System Settings and Foqos are never blocked.")
          .font(.caption)
          .foregroundStyle(.secondary)
      }
    }
  }

  private func selectDefaultProfile() {
    let ids = appBlocker.lists.profiles.map(\.profileId)
    if selectedProfileId == nil || !ids.contains(selectedProfileId!) {
      selectedProfileId = ids.first
    }
  }

  private func addApps(to profileId: UUID, existing: [BlockedApp]) {
    let panel = NSOpenPanel()
    panel.title = "Choose Apps to Block"
    panel.prompt = "Block"
    panel.allowsMultipleSelection = true
    panel.canChooseDirectories = false
    panel.allowedContentTypes = [.application]
    panel.directoryURL = URL(fileURLWithPath: "/Applications")
    guard panel.runModal() == .OK else {
      return
    }

    let added = panel.urls.compactMap { url -> BlockedApp? in
      guard let bundleId = Bundle(url: url)?.bundleIdentifier else {
        return nil
      }
      var name = FileManager.default.displayName(atPath: url.path)
      if name.hasSuffix(".app") {
        name.removeLast(4)
      }
      return BlockedApp(bundleId: bundleId, name: name)
    }
    appBlocker.setApps(existing + added, for: profileId)
  }

  private func icon(for bundleId: String) -> NSImage {
    if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleId) {
      return NSWorkspace.shared.icon(forFile: url.path)
    }
    return NSWorkspace.shared.icon(for: .application)
  }
}
