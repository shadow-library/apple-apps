import ReaderCore
import ShadowAppShell
import ShadowDesignSystem
import SwiftUI

struct SourceDetailView: View {
  let id: UUID
  @Bindable var model: SourcesModel
  var openInBrowse: ((UUID) -> Void)?
  @State private var name = ""
  @State private var token = ""
  @Environment(\.dismiss) private var dismiss

  var body: some View {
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
    .navigationTitle(Text(verbatim: model.source(id)?.name ?? ""))
    .shadowScreen(.pushed)
    .task { await model.loadFacts(id) }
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
        "“\(source.name)” is removed from your library on every device. Novels you got from it stay, with every chapter you downloaded, but they’re no longer updated. Its list and its access token are removed from each device.",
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

  private func page(_ source: CatalogSourceSummary) -> some View {
    VStack(alignment: .leading, spacing: Spacing.space5) {
      ShadowGroupedSection {
        ShadowListRow(title: Text("Server", tableName: "Settings"), value: Text(verbatim: CatalogAddress.host(of: source.url)))
          .accessibilityElement(children: .combine)
          .accessibilityIdentifier(SettingsAccessibilityID.sourceHost)
        Divider()
        ShadowListRow(title: Text("Address", tableName: "Settings"), subtitle: Text(verbatim: CatalogAddress.display(source.url)))
          .accessibilityElement(children: .combine)
          .accessibilityIdentifier(SettingsAccessibilityID.sourceAddress)
        if let facts = model.facts[source.id] {
          Divider()
          ShadowListRow(title: Text("Novels", tableName: "Settings"), value: Text(facts.count, format: .number))
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier(SettingsAccessibilityID.sourceCount)
          Divider()
          ShadowListRow(title: Text("Run by", tableName: "Settings"), value: Text(verbatim: facts.contact))
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier(SettingsAccessibilityID.sourceContact)
        }
        Divider()
        ShadowListRow(title: Text("Refreshed", tableName: "Settings"), value: refreshedText(source))
          .accessibilityElement(children: .combine)
          .accessibilityIdentifier(SettingsAccessibilityID.sourceLastRefreshed)
      } header: {
        ShadowSectionHeader(Text("Catalog", tableName: "Settings"))
      }
      actions(source)
      if let failure = model.refreshFailures[source.id] {
        ShadowCallout(
          Text("The catalog couldn’t be refreshed", tableName: "Settings"), message: failure.text, intent: .warning,
          identifier: SettingsAccessibilityID.sourceRefreshFailure)
      }
      SettingsField(label: Text("Name", tableName: "Settings")) {
        HStack(spacing: Spacing.space2) {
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
      tokenSection(source)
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

  private var trimmedName: String { name.trimmingCharacters(in: .whitespacesAndNewlines) }

  private func refreshedText(_ source: CatalogSourceSummary) -> Text {
    guard let indexedAt = source.indexedAt else { return Text("Not yet", tableName: "Settings") }
    return Text(indexedAt, format: .relative(presentation: .named))
  }

  private func actions(_ source: CatalogSourceSummary) -> some View {
    HStack(spacing: Spacing.space3) {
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

  private func tokenSection(_ source: CatalogSourceSummary) -> some View {
    let input = CatalogTokenInput(token)
    return SettingsField(label: Text("Access token", tableName: "Settings")) {
      if let state = model.tokens[source.id] {
        tokenStatus(state)
          .shadowFont(.footnote)
          .foregroundStyle(ShadowColor.textSecondary)
          .accessibilityIdentifier(SettingsAccessibilityID.sourceTokenStatus)
      }
      SecureField(text: $token, prompt: Text("Paste a new token", tableName: "Settings")) { Text("Access token", tableName: "Settings") }
        .catalogTokenField()
        .shadowField(identifier: SettingsAccessibilityID.sourceToken)
        .shadowValidation(input == .invalid ? Text("This doesn’t look like an access token.", tableName: "Settings") : nil, identifier: SettingsAccessibilityID.sourceTokenError)
      HStack(spacing: Spacing.space3) {
        Button {
          if model.saveToken(input, for: source.id) { token = "" }
        } label: {
          Text("Save Token", tableName: "Settings")
        }
        .buttonStyle(.shadowTinted)
        .disabled(input.token == nil)
        .accessibilityIdentifier(SettingsAccessibilityID.sourceSaveToken)
        if model.tokens[source.id] == .saved {
          Button(role: .destructive) {
            model.removeToken(for: source.id)
          } label: {
            Text("Remove Token", tableName: "Settings")
          }
          .buttonStyle(.shadowBordered)
          .accessibilityIdentifier(SettingsAccessibilityID.sourceRemoveToken)
        }
      }
    }
  }

  private func tokenStatus(_ state: TokenState) -> Text {
    switch state {
    case .saved: Text("A token is saved on this device. It’s never shown or synced.", tableName: "Settings")
    case .absent: Text("No token. Public catalogs need none.", tableName: "Settings")
    case .unreadable: Text("This device’s Keychain can’t be read.", tableName: "Settings")
    }
  }
}
