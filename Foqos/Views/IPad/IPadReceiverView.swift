import FamilyControls
import SwiftUI

/// Root screen on iPad. The iPad only follows the iPhone: no session controls here, and nothing on
/// this screen publishes session state.
struct IPadReceiverView: View {
  @EnvironmentObject private var requestAuthorizer: RequestAuthorizer
  @ObservedObject private var controller = IPadSyncController.shared
  @State private var pickingProfile: IPadProfileCatalog.Entry?
  @State private var pickerSelection = FamilyActivitySelection()

  var body: some View {
    NavigationStack {
      List {
        Section {
          statusRow
          Button("Check now") {
            Task { await controller.sync(.foreground) }
          }
        } footer: {
          Text("Start and stop sessions by tapping your tag with your iPhone.")
        }

        if controller.notificationAccess == .off {
          Section {
            Button("Turn on notifications") { openNotificationSettings() }
          } footer: {
            Text(
              "With notifications off, this iPad only follows your iPhone while Foqos is open.")
          }
        }

        if !requestAuthorizer.isAuthorized {
          Section {
            Button("Allow Screen Time access") { requestAuthorizer.requestAuthorization() }
          } footer: {
            Text("Foqos needs Screen Time access on this iPad to block apps.")
          }
        }

        Section {
          if let profiles = controller.catalog?.profiles, !profiles.isEmpty {
            ForEach(profiles) { profile in
              profileRow(profile)
            }
          } else {
            Text("Turn on Sync to iPad for a profile on your iPhone.")
              .foregroundStyle(.secondary)
          }
        } header: {
          Text("Profiles from your iPhone")
        } footer: {
          Text(
            "Apps you picked on your iPhone are blocked here too. Add extra apps for this iPad if you like."
          )
        }
      }
      .navigationTitle("Foqos")
    }
    .onAppear { requestAuthorizer.refreshAuthorizationStatus() }
    .sheet(item: $pickingProfile) { profile in
      NavigationStack {
        FamilyActivityPicker(selection: $pickerSelection)
          .navigationTitle(profile.name)
          .navigationBarTitleDisplayMode(.inline)
          .toolbar {
            ToolbarItem(placement: .cancellationAction) {
              Button("Cancel") { pickingProfile = nil }
            }
            ToolbarItem(placement: .confirmationAction) {
              Button("Done") {
                controller.updateSelection(pickerSelection, for: profile.profileId)
                pickingProfile = nil
              }
            }
          }
      }
    }
  }

  @ViewBuilder private var statusRow: some View {
    if let profileId = controller.shieldedProfileId {
      let name = controller.catalog?.profiles.first { $0.profileId == profileId }?.name
      Label("Blocking \(name ?? "a profile")", systemImage: "lock.fill")
    } else if case .applied(.missingSelection(let profileId)) = controller.lastResult {
      let name = controller.catalog?.profiles.first { $0.profileId == profileId }?.name
      Label(
        "\(name ?? "A profile") is active, but no apps are picked on this iPad",
        systemImage: "exclamationmark.triangle")
    } else if controller.lastResult == .fetchFailed {
      Label("Couldn't reach iCloud. The current state is kept.", systemImage: "icloud.slash")
    } else {
      Label("Not blocking", systemImage: "lock.open")
    }
  }

  private func openNotificationSettings() {
    guard let url = URL(string: UIApplication.openNotificationSettingsURLString) else { return }
    UIApplication.shared.open(url)
  }

  private func profileRow(_ profile: IPadProfileCatalog.Entry) -> some View {
    let selection = controller.selection(for: profile.profileId)
    let count = selection.applicationTokens.count + selection.categoryTokens.count
    return Button {
      pickerSelection = selection
      pickingProfile = profile
    } label: {
      HStack {
        Text(profile.name)
        Spacer()
        Text(count == 0 ? "iPhone apps" : "iPhone apps + \(count)")
          .foregroundStyle(.secondary)
      }
    }
    .disabled(!requestAuthorizer.isAuthorized)
  }
}

#Preview {
  IPadReceiverView()
    .environmentObject(RequestAuthorizer())
}
