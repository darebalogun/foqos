import FamilyControls
import Foundation

/// The iPad's own app picks per profile. Tokens are device-scoped, so these stay on the iPad (app
/// group defaults, so a notification extension can read them) and are never synced.
struct IPadProfileSelectionStore {
  static let storeKey = "ipadSync.profileSelections"

  static var shared: IPadProfileSelectionStore? {
    ActiveSessionSequence.sharedDefaults.map(IPadProfileSelectionStore.init(defaults:))
  }

  let defaults: UserDefaults

  func selection(for profileId: UUID) -> FamilyActivitySelection? {
    all()[profileId.uuidString]
  }

  func setSelection(_ selection: FamilyActivitySelection, for profileId: UUID) {
    var selections = all()
    selections[profileId.uuidString] = selection
    save(selections)
  }

  func removeSelection(for profileId: UUID) {
    var selections = all()
    selections.removeValue(forKey: profileId.uuidString)
    save(selections)
  }

  private func all() -> [String: FamilyActivitySelection] {
    guard let data = defaults.data(forKey: Self.storeKey) else { return [:] }
    return (try? JSONDecoder().decode([String: FamilyActivitySelection].self, from: data)) ?? [:]
  }

  private func save(_ selections: [String: FamilyActivitySelection]) {
    guard let data = try? JSONEncoder().encode(selections) else { return }
    defaults.set(data, forKey: Self.storeKey)
  }
}
