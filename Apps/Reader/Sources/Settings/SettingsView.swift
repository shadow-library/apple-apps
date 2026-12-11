import ReaderCore
import ShadowAppShell
import ShadowDesignSystem
import SwiftUI

struct SettingsHooks {
  var readingDefaults: (() -> AnyView)?
  var syncSettings: (() -> AnyView)?
  var openInBrowse: ((UUID) -> Void)?
  /// True only where the window sets `.diagnosticsSources`, which About reads but an app cannot.
  var offersDiagnostics = false
}

struct SettingsTab: View {
  let context: SettingsContext
  let hooks: SettingsHooks
  let ownsStack: Bool
  @State private var model: SettingsModel
  @State private var path: [SettingsRoute] = []

  /// Without its own stack, as the middle column of a split view, a setting opens in the detail column's stack.
  init(context: SettingsContext, hooks: SettingsHooks, ownsStack: Bool = true) {
    self.context = context
    self.hooks = hooks
    self.ownsStack = ownsStack
    _model = State(initialValue: SettingsModel(context: context))
  }

  var body: some View {
    Group {
      if ownsStack {
        NavigationStack(path: $path) { list }
      } else {
        list
      }
    }
    .task { await model.observe() }
  }

  private var list: some View {
    SettingsView(model: model, hooks: hooks)
      .navigationDestination(for: SettingsRoute.self) { route in destination(route) }
  }

  @ViewBuilder
  private func destination(_ route: SettingsRoute) -> some View {
    switch route {
    case .sources: SourcesView(model: model.sources)
    case .source(let id): SourceDetailView(id: id, model: model.sources, openInBrowse: hooks.openInBrowse)
    case .updates: UpdateSettingsView(model: model)
    case .storage:
      if let storage = context.storage { StorageView(context: storage) }
    case .readingDefaults:
      if let readingDefaults = hooks.readingDefaults { readingDefaults() }
    case .sync:
      if let syncSettings = hooks.syncSettings { syncSettings() }
    case .about: AboutView(identity: .reader, disclosures: AboutDisclosure.reader)
    }
  }
}

struct SettingsView: View {
  @Bindable var model: SettingsModel
  let hooks: SettingsHooks

  var body: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: Spacing.space5) {
        if case .failed(let error) = model.settings.state {
          ShadowCallout(Text("Your settings couldn’t be read", tableName: "Settings"), message: error.text, intent: .danger, identifier: SettingsAccessibilityID.homeFailed)
        }
        ShadowGroupedSection {
          Picker(selection: Binding(get: { model.appTheme }, set: { theme in Task { await model.setAppTheme(theme) } })) {
            ForEach(AppTheme.allCases, id: \.self) { theme in
              SettingsText.theme(theme).tag(theme).accessibilityIdentifier(SettingsAccessibilityID.appearanceOption(theme.rawValue))
            }
          } label: {
            Text("Appearance", tableName: "Settings")
          }
          .pickerStyle(.segmented)
          .padding(Spacing.space4)
          .accessibilityIdentifier(SettingsAccessibilityID.appearance)
          if hooks.readingDefaults != nil {
            Divider()
            link(.readingDefaults, title: Text("Reading Defaults", tableName: "Settings"), identifier: SettingsAccessibilityID.readingDefaults)
          }
        } header: {
          ShadowSectionHeader(Text("Appearance", tableName: "Settings"))
        }
        ShadowGroupedSection {
          link(.sources, title: Text("Sources", tableName: "Settings"), value: sourcesValue, identifier: SettingsAccessibilityID.sources)
          Divider()
          link(.updates, title: Text("Updates", tableName: "Settings"), value: SettingsText.policy(model.policy), identifier: SettingsAccessibilityID.updates)
          if model.context.storage != nil {
            Divider()
            link(.storage, title: Text("Storage", tableName: "Settings"), identifier: SettingsAccessibilityID.storage)
          }
          if hooks.syncSettings != nil {
            Divider()
            link(.sync, title: Text("Sync", tableName: "Settings"), identifier: SettingsAccessibilityID.sync)
          }
        } header: {
          ShadowSectionHeader(Text("Library", tableName: "Settings"))
        }
        ShadowGroupedSection {
          link(.about, title: Text("About Shadow Reader", tableName: "Settings"), identifier: SettingsAccessibilityID.about)
        } header: {
          ShadowSectionHeader(Text("About", tableName: "Settings"))
        } footer: {
          if !hooks.offersDiagnostics {
            Text("What leaves this device is listed under About.", tableName: "Settings")
          } else {
            Text("What leaves this device, and the diagnostics you can share, are under About.", tableName: "Settings")
          }
        }
      }
      .padding(.horizontal, Spacing.space4)
      .padding(.bottom, Spacing.space6)
      .frame(maxWidth: ShadowMetrics.readableWidth, alignment: .leading)
      .frame(maxWidth: .infinity)
    }
    .navigationTitle(Text("Settings", tableName: "Settings"))
    .shadowScreen(.root)
    .alert(
      Text(verbatim: model.failure?.headline ?? ""), isPresented: Binding(get: { model.failure != nil }, set: { if !$0 { model.failure = nil } }),
      presenting: model.failure
    ) { _ in
      Button {
        model.failure = nil
      } label: {
        Text("OK", tableName: "Settings")
      }
      .accessibilityIdentifier(SettingsAccessibilityID.updatesAlertOK)
    } message: { failure in
      if let detail = failure.detail { Text(verbatim: detail) }
    }
  }

  private var sourcesValue: Text? {
    guard let sources = model.sources.sources.state.value else { return nil }
    return Text(sources.count, format: .number)
  }

  private func link(_ route: SettingsRoute, title: Text, value: Text? = nil, identifier: String) -> some View {
    NavigationLink(value: route) {
      ShadowListRow(title: title, value: value, accessory: .chevron)
    }
    .buttonStyle(.shadowRow)
    .accessibilityIdentifier(identifier)
  }
}

enum SettingsText {
  static func theme(_ theme: AppTheme) -> Text {
    switch theme {
    case .system: Text("System", tableName: "Settings")
    case .light: Text("Light", tableName: "Settings")
    case .dark: Text("Dark", tableName: "Settings")
    }
  }

  static func policy(_ policy: UpdatePolicy) -> Text {
    guard policy.schedule == .daily else { return Text("Manual", tableName: "Settings") }
    return policy.checksOnWiFiOnly ? Text("Daily, Wi-Fi only", tableName: "Settings") : Text("Daily", tableName: "Settings")
  }
}

extension AboutDisclosure {
  static var reader: [AboutDisclosure] {
    [
      AboutDisclosure(
        id: "catalogs", systemImage: "square.grid.2x2",
        text: LocalizedStringResource(
          "When you browse, refresh, check for updates or download, Shadow Reader asks the catalogs you added, or the service that stores them, such as GitHub, for their lists, novels and covers, with the access token you saved for that catalog, or signed with the storage keys you saved for it; the secret key itself is never sent. Your reading progress, bookmarks and notes are never sent to a catalog. A catalog, and the service that stores it, can see which of its novels and chapters you look at, follow or download, whose token or keys you use, and your network address.",
          table: "Settings")),
      AboutDisclosure(
        id: "catalog-tokens", systemImage: "key",
        text: LocalizedStringResource("Catalog access tokens and storage keys stay in this device’s Keychain and never sync.", table: "Settings")),
      .sync(app: .reader),
      AboutDisclosure(
        id: "keychain", systemImage: "key.icloud",
        text: LocalizedStringResource(
          "While iCloud Keychain is on, Shadow Reader keeps your library’s sync keys and the storage credentials you saved for sync in it, end-to-end encrypted by Apple.",
          table: "Settings")),
      .nothingElse(app: .reader),
    ]
  }
}
