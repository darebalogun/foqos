import SwiftUI

/// One-tap chips that add common sites as typed Blocked Domains, which block on iPhone, iPad and
/// Mac (unlike sites picked in Apple's picker, which stay on iPhone and iPad).
struct CommonSitesQuickAdd: View {
  @Binding var domains: [String]
  let isDisabled: Bool

  var body: some View {
    let suggestions = CommonSites.suggestions(excluding: domains)
    if !suggestions.isEmpty {
      VStack(alignment: .leading, spacing: 6) {
        Text("Quick add (blocks on all your devices)")
          .font(.caption)
          .foregroundStyle(.secondary)
        ScrollView(.horizontal, showsIndicators: false) {
          HStack(spacing: 8) {
            ForEach(suggestions, id: \.self) { site in
              Button {
                domains = CommonSites.adding(site, to: domains)
              } label: {
                Label(site, systemImage: "plus")
                  .font(.caption)
              }
              .buttonStyle(.bordered)
              .accessibilityLabel("Add \(site)")
            }
          }
        }
      }
      .disabled(isDisabled)
    }
  }
}
