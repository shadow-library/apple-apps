import ReaderCore
import ShadowAppShell
import ShadowDesignSystem
import SwiftUI

struct SourceDetailView: View {
  let id: UUID
  @Bindable var model: SourcesModel
  var openInBrowse: ((UUID) -> Void)?
  @State private var name = ""
  @FocusState private var focus: CatalogField?
  @Environment(\.dismiss) private var dismiss
  @Environment(\.dynamicTypeSize) private var dynamicTypeSize
  @Environment(\.accessibilityReduceMotion) private var reduceMotion

  private enum Anchor: Hashable {
    case access
  }

  var body: some View {
    ScrollViewReader { scroll in
      content
        .keepsVisible($focus, in: scroll, reduceMotion: reduceMotion)
        .onChange(of: model.accessRefusal(of: id)) { if model.accessRefusal(of: id) != nil { scroll.show(Anchor.access, at: .top, reduceMotion: reduceMotion) } }
    }
    .navigationTitle(Text(verbatim: model.source(id)?.name ?? ""))
    .shadowScreen(.pushed)
    .task(id: model.source(id)?.url) {
      guard let source = model.source(id) else { return }
      await model.loadFacts(source)
    }
    .task(id: model.source(id)?.name) { name = model.source(id)?.name ?? name }
    .confirmationDialog(
      Text("Remove this catalog?", tableName: "Settings"),
      isPresented: Binding(get: { model.removing != nil }, set: { if !$0 { model.removing = nil } }), titleVisibility: .visible, presenting: model.removing
    ) { source in
      Button(role: .destructive) {
        Task { if await model.remove(source) { dismiss() } }
      } label: {
        Text("Remove Catalog", tableName: "Settings")
      }
      .accessibilityIdentifier(SettingsAccessibilityID.sourceRemoveConfirm)
      Button(role: .cancel) {
      } label: {
        Text("Cancel", tableName: "Settings")
      }
      .accessibilityIdentifier(SettingsAccessibilityID.sourceRemoveCancel)
    } message: { source in
      Text(
        "“\(source.name)” is removed from your library on every device. Novels you got from it stay, with every chapter you downloaded, but they’re no longer updated. Its list, and the token or keys you saved for it, are removed from each device.",
        tableName: "Settings")
    }
    .alert(
      Text(verbatim: model.failure?.headline ?? ""), isPresented: Binding(get: { model.failure != nil }, set: { if !$0 { model.failure = nil } }),
      presenting: model.failure
    ) { _ in
      Button {
        model.failure = nil
      } label: {
        Text("OK", tableName: "Settings")
      }
      .accessibilityIdentifier(SettingsAccessibilityID.sourceAlertOK)
    } message: { failure in
      if let detail = failure.detail { Text(verbatim: detail) }
    }
  }

  private var content: some View {
    ScrollView {
      Group {
        if let source = model.source(id) {
          page(source)
        } else if model.sources.state.value != nil {
          ShadowContentUnavailable(
            Text("This catalog isn’t in your library anymore", tableName: "Settings"), systemImage: "questionmark.folder",
            message: Text("It may have been removed on another device.", tableName: "Settings"), identifier: SettingsAccessibilityID.sourceMissing)
        } else {
          ProgressView().frame(maxWidth: .infinity, minHeight: 120)
        }
      }
      .padding(.horizontal, Spacing.space4)
      .padding(.bottom, Spacing.space6)
      .frame(maxWidth: ShadowMetrics.readableWidth, alignment: .leading)
      .frame(maxWidth: .infinity)
    }
  }

  private func page(_ source: CatalogSourceSummary) -> some View {
    VStack(alignment: .leading, spacing: Spacing.space5) {
      ShadowGroupedSection {
        place(CatalogPlace(source.url), host: CatalogAddress.host(of: source.url))
        SourceFactRow(title: Text("Address", tableName: "Settings"), value: Text(address: CatalogAddress.display(source.url)), identifier: SettingsAccessibilityID.sourceAddress)
        if let facts = model.facts[source.id] {
          Divider()
          ShadowListRow(title: Text("Novels", tableName: "Settings"), value: Text(facts.count, format: .number))
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier(SettingsAccessibilityID.sourceCount)
          Divider()
          SourceFactRow(title: Text("Run by", tableName: "Settings"), value: Text(address: facts.contact), identifier: SettingsAccessibilityID.sourceContact)
        }
        Divider()
        ShadowListRow(title: Text("Refreshed", tableName: "Settings"), value: refreshedText(source))
          .accessibilityElement(children: .combine)
          .accessibilityIdentifier(SettingsAccessibilityID.sourceLastRefreshed)
      } header: {
        ShadowSectionHeader(Text("Catalog", tableName: "Settings"))
      }
      actions(source)
      if let failure = model.refreshFailures[source.id], model.accessRefusal(of: source.id) == nil {
        ShadowCallout(
          Text("The catalog couldn’t be refreshed", tableName: "Settings"), message: failure.text, intent: .warning,
          identifier: SettingsAccessibilityID.sourceRefreshFailure)
      }
      SettingsField(label: Text("Name", tableName: "Settings")) {
        nameLayout {
          TextField(text: $name, prompt: Text(verbatim: source.name)) { Text("Name", tableName: "Settings") }
            .shadowField(identifier: SettingsAccessibilityID.sourceName)
          Button {
            Task { _ = await model.rename(source.id, to: name) }
          } label: {
            Text("Save", tableName: "Settings")
          }
          .buttonStyle(.shadowTinted)
          .disabled(trimmedName.isEmpty || trimmedName == source.name)
          .accessibilityIdentifier(SettingsAccessibilityID.sourceSaveName)
        }
      }
      if let state = model.credentials[source.id] {
        SourceAccessView(source: source, state: state, model: model, focus: $focus).id(Anchor.access)
      }
      Button(role: .destructive) {
        model.removing = source
      } label: {
        Text("Remove Catalog", tableName: "Settings").frame(maxWidth: .infinity)
      }
      .buttonStyle(.shadowBordered)
      .accessibilityIdentifier(SettingsAccessibilityID.sourceRemove)
    }
    .padding(.top, Spacing.space4)
  }

  @ViewBuilder
  private func place(_ place: CatalogPlace, host: String) -> some View {
    switch place {
    case .web:
      SourceFactRow(title: Text("Server", tableName: "Settings"), value: Text(address: host), identifier: SettingsAccessibilityID.sourceHost)
      Divider()
    case .bucket(let place):
      SourceFactRow(
        title: Text("Provider", tableName: "Settings"), value: Text(verbatim: CatalogS3Form.Provider(place.service).name),
        identifier: SettingsAccessibilityID.sourceProvider(CatalogS3Form.Provider(place.service).rawValue))
      Divider()
      if place.jurisdiction != .automatic {
        SourceFactRow(
          title: Text("Jurisdiction", tableName: "Settings"), value: Text(verbatim: place.jurisdiction.name), identifier: SettingsAccessibilityID.sourceJurisdiction)
        Divider()
      }
      SourceFactRow(title: Text("Bucket", tableName: "Settings"), value: Text(address: place.bucket), identifier: SettingsAccessibilityID.sourceBucket)
      Divider()
      folder(place.folder)
    case .repository(let location):
      SourceFactRow(
        title: Text("Repository", tableName: "Settings"), value: Text(address: "\(location.owner)/\(location.repository)"), identifier: SettingsAccessibilityID.sourceRepository)
      Divider()
      SourceFactRow(title: Text("Branch", tableName: "Settings"), value: Text(address: location.branch), identifier: SettingsAccessibilityID.sourceBranch)
      Divider()
      folder(location.folder)
    }
  }

  @ViewBuilder
  private func folder(_ folder: String) -> some View {
    SourceFactRow(
      title: Text("Folder", tableName: "Settings"), value: folder.isEmpty ? Text("Top level", tableName: "Settings") : Text(address: folder),
      identifier: SettingsAccessibilityID.sourceFolder)
    Divider()
  }

  private var nameLayout: AnyLayout {
    dynamicTypeSize.isAccessibilitySize
      ? AnyLayout(VStackLayout(alignment: .leading, spacing: Spacing.space2)) : AnyLayout(HStackLayout(spacing: Spacing.space2))
  }

  private var trimmedName: String { name.trimmingCharacters(in: .whitespacesAndNewlines) }

  private func refreshedText(_ source: CatalogSourceSummary) -> Text {
    guard let indexedAt = source.indexedAt else { return Text("Not yet", tableName: "Settings") }
    return Text(indexedAt, format: .relative(presentation: .named))
  }

  private func actions(_ source: CatalogSourceSummary) -> some View {
    ViewThatFits(in: .horizontal) {
      HStack(spacing: Spacing.space3) { actionPair(source) }
      VStack(alignment: .leading, spacing: Spacing.space3) { actionPair(source) }
    }
  }

  @ViewBuilder
  private func actionPair(_ source: CatalogSourceSummary) -> some View {
    Button {
      Task { await model.refresh(source) }
    } label: {
      HStack(spacing: Spacing.space2) {
        if model.refreshing.contains(source.id) { ProgressView().controlSize(.small).accessibilityIdentifier(SettingsAccessibilityID.sourceRefreshing) }
        Text("Refresh", tableName: "Settings")
      }
    }
    .buttonStyle(.shadowTinted)
    .disabled(model.refreshing.contains(source.id))
    .accessibilityIdentifier(SettingsAccessibilityID.sourceRefresh)
    if let openInBrowse {
      Button {
        openInBrowse(source.id)
      } label: {
        Text("Open in Browse", tableName: "Settings")
      }
      .buttonStyle(.shadowTinted)
      .accessibilityIdentifier(SettingsAccessibilityID.sourceOpenInBrowse)
    }
  }
}

/// A list row cuts its value off after two lines, and an address must be read whole.
private struct SourceFactRow: View {
  let title: Text
  let value: Text
  let identifier: String

  var body: some View {
    let metrics = ShadowListMetrics()
    let title = title.shadowFont(.body).foregroundStyle(ShadowColor.textPrimary)
    let value = value.shadowFont(.body).foregroundStyle(ShadowColor.textSecondary)
    ViewThatFits(in: .horizontal) {
      HStack(alignment: .firstTextBaseline, spacing: Spacing.space3) {
        title
        Spacer(minLength: 0)
        value
      }
      VStack(alignment: .leading, spacing: Spacing.space05) {
        title
        value.fixedSize(horizontal: false, vertical: true)
      }
    }
    .padding(metrics.rowInsets)
    .frame(maxWidth: .infinity, minHeight: metrics.minimumRowHeight, alignment: .leading)
    .accessibilityElement(children: .combine)
    .accessibilityIdentifier(identifier)
  }
}
