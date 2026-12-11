import ReaderCore
import ShadowAppShell
import ShadowDesignSystem
import SwiftUI

struct SourcesView: View {
  @Bindable var model: SourcesModel

  var body: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: Spacing.space5) {
        content
        Text(
          "A catalog is a website, a storage bucket or a GitHub repository that publishes novels in Shadow Reader’s format. Its list is kept on this device so Browse works offline. Access tokens and storage keys stay in this device’s Keychain, are never synced, and are used only for the address you saved them for.",
          tableName: "Settings"
        )
        .shadowFont(.footnote)
        .foregroundStyle(ShadowColor.textSecondary)
        .accessibilityIdentifier(SettingsAccessibilityID.sourcesPrivacy)
      }
      .padding(.horizontal, Spacing.space4)
      .padding(.bottom, Spacing.space6)
      .frame(maxWidth: ShadowMetrics.readableWidth, alignment: .leading)
      .frame(maxWidth: .infinity)
    }
    .navigationTitle(Text("Sources", tableName: "Settings"))
    .shadowScreen(.pushed)
    .toolbar {
      ToolbarItem(placement: .primaryAction) {
        Button {
          model.adding = true
        } label: {
          Label {
            Text("Add Catalog", tableName: "Settings")
          } icon: {
            Image(systemName: "plus")
          }
        }
        .shadowBarItem()
        .accessibilityIdentifier(SettingsAccessibilityID.sourcesAdd)
      }
    }
    .task { await model.observe() }
    .sheet(isPresented: $model.adding) {
      NavigationStack { AddCatalogSheet(service: model.service) }
    }
  }

  @ViewBuilder
  private var content: some View {
    switch model.sources.state {
    case .loading:
      ProgressView().frame(maxWidth: .infinity, minHeight: 120).accessibilityIdentifier(SettingsAccessibilityID.sourcesLoading)
    case .failed(let error):
      ShadowContentUnavailable(Text("Your catalogs couldn’t be read", tableName: "Settings"), kind: .error, message: error.text, identifier: SettingsAccessibilityID.sourcesFailed)
    case .loaded(let sources) where sources.isEmpty:
      ShadowContentUnavailable(
        Text("No catalogs yet", tableName: "Settings"), systemImage: "square.grid.2x2",
        message: Text("Add a catalog to browse and download its novels. Files you import need no catalog.", tableName: "Settings"),
        identifier: SettingsAccessibilityID.sourcesEmpty
      ) {
        Button {
          model.adding = true
        } label: {
          Text("Add Catalog", tableName: "Settings")
        }
        .accessibilityIdentifier(SettingsAccessibilityID.sourcesEmptyAdd)
      }
    case .loaded(let sources):
      ShadowGroupedSection {
        ForEach(sources) { source in
          NavigationLink(value: SettingsRoute.source(source.id)) {
            SourceRow(source: source, facts: model.facts[source.id], credential: model.credentials[source.id])
          }
          .buttonStyle(.shadowRow)
          .accessibilityIdentifier(SettingsAccessibilityID.sourceRow(source.id))
          .task(id: source.url) { await model.loadFacts(source) }
          if source.id != sources.last?.id { Divider() }
        }
      } header: {
        ShadowSectionHeader(Text("Catalogs", tableName: "Settings"))
      }
    }
  }
}

private struct SourceRow: View {
  let source: CatalogSourceSummary
  let facts: SourceFacts?
  let credential: CredentialState?

  var body: some View {
    HStack(spacing: Spacing.space3) {
      VStack(alignment: .leading, spacing: Spacing.space05) {
        Text(verbatim: source.name).shadowFont(.body).foregroundStyle(ShadowColor.textPrimary)
        SourceText.summary(source, facts: facts).shadowFont(.footnote).foregroundStyle(ShadowColor.textSecondary)
      }
      Spacer(minLength: 0)
      if credential?.isPrivate == true { ShadowBadge(Text("Private", tableName: "Settings"), intent: .neutral) }
      Image(systemName: "chevron.right").foregroundStyle(ShadowColor.textTertiary).accessibilityHidden(true)
    }
    .padding(.horizontal, Spacing.space4)
    .padding(.vertical, Spacing.space2)
    .frame(maxWidth: .infinity, minHeight: ShadowMetrics.tapTarget, alignment: .leading)
    .contentShape(Rectangle())
  }
}

enum SourceText {
  static func summary(_ source: CatalogSourceSummary, facts: SourceFacts?) -> Text {
    var parts = [source.host]
    if let facts { parts.append(String(localized: "\(facts.count) novels", table: "Settings")) }
    if source.indexedAt == nil { parts.append(String(localized: "not refreshed yet", table: "Settings")) }
    return Text(verbatim: parts.joined(separator: " · "))
  }
}
