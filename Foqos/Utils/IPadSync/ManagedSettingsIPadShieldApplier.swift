import FamilyControls
import Foundation
import ManagedSettings

/// Shields apps on the iPad with the iPad's own app selection for a profile. Selections are picked
/// on the iPad and never synced (tokens are device-scoped). Uses its own named store so it can't
/// collide with the iPhone-style session restrictions.
final class ManagedSettingsIPadShieldApplier: IPadShieldApplying {
  private let store = ManagedSettingsStore(named: ManagedSettingsStore.Name("foqosIPadSync"))
  private let selection: (UUID) -> FamilyActivitySelection?

  init(selection: @escaping (UUID) -> FamilyActivitySelection?) {
    self.selection = selection
  }

  func shield(profileId: UUID) -> Bool {
    guard let selection = selection(profileId),
      !selection.applicationTokens.isEmpty || !selection.categoryTokens.isEmpty
        || !selection.webDomainTokens.isEmpty
    else { return false }

    store.shield.applications = selection.applicationTokens
    store.shield.applicationCategories = .specific(selection.categoryTokens)
    store.shield.webDomains = selection.webDomainTokens
    store.shield.webDomainCategories = .specific(selection.categoryTokens)
    return true
  }

  func lift() {
    store.clearAllSettings()
  }
}
