import FamilyControls
import Foundation
import ManagedSettings

/// Shields apps on the iPad with the iPhone's synced picks plus the iPad's own extra picks for a
/// profile, and filters websites with the profile's synced domain rules (same mapping as the
/// iPhone). Uses its own named store so it can't
/// collide with the iPhone-style session restrictions.
final class ManagedSettingsIPadShieldApplier: IPadShieldApplying {
  private let store = ManagedSettingsStore(named: ManagedSettingsStore.Name("foqosIPadSync"))
  private let selection: (UUID) -> FamilyActivitySelection?
  private let mode: () -> IPadAppSyncMode

  init(
    selection: @escaping (UUID) -> FamilyActivitySelection?,
    mode: @escaping () -> IPadAppSyncMode = { IPadAppSyncMode.current() }
  ) {
    self.selection = selection
    self.mode = mode
  }

  func shield(profileId: UUID, web: IPadWebRules, apps: IPadSyncedApps) -> Bool {
    let selection = IPadAppSelectionResolver.resolve(
      mode: mode(), synced: apps.selectionData, local: self.selection(profileId)
    ).selection
    let hasPicks =
      !selection.applicationTokens.isEmpty || !selection.categoryTokens.isEmpty
      || !selection.webDomainTokens.isEmpty
    guard hasPicks || web.blocksAnything else { return false }

    // Every property is set (nil when unused) so switching profiles leaves nothing stale.
    store.shield.applications =
      selection.applicationTokens.isEmpty ? nil : selection.applicationTokens
    store.shield.applicationCategories =
      selection.categoryTokens.isEmpty ? nil : .specific(selection.categoryTokens)
    store.shield.webDomains = selection.webDomainTokens.isEmpty ? nil : selection.webDomainTokens
    store.shield.webDomainCategories =
      selection.categoryTokens.isEmpty ? nil : .specific(selection.categoryTokens)

    let domains = Set(web.domains.map { WebDomain(domain: $0) })
    switch web.mode {
    case .allowOnly:
      store.webContent.blockedByFilter = .all(except: domains)
    case .block:
      store.webContent.blockedByFilter = domains.isEmpty ? nil : .specific(domains)
    }
    return true
  }

  func lift() {
    store.clearAllSettings()
  }
}
