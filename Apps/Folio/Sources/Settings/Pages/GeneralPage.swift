import FolioCore
import ShadowAppShell
import ShadowDesignSystem
import SwiftUI

/// What the workspace is called and how it counts weeks, which every device shares, and how the app looks on this one.
struct GeneralPage: View {
  @Environment(FolioServices.self) private var services
  @Environment(FolioWindowModel.self) private var window

  var body: some View {
    Form {
      if let settings = services.library.settings {
        WorkspaceSection(settings: settings, workspace: services.workspace, window: window)
      } else if let failure = services.library.failure {
        Section {
          SettingsFailure(failure: failure, identifier: SettingsAccessibilityID.generalFailure, retryIdentifier: SettingsAccessibilityID.generalTryAgain) {
            services.library.retry()
          }
        }
      } else {
        Section { ShadowLoading(Text("Reading your settings", tableName: "Settings"), extent: .section) }
      }
      AppearanceSection()
      #if os(macOS)
        // The list of pages that iPhone and iPad begin with is the window's tabs here, and this is too little for one.
        Section { SettingsPageLink(page: .schedule) }
      #endif
    }
    .settingsForm()
    .scrollDismissesKeyboard(.interactively)
  }
}

private struct WorkspaceSection: View {
  let settings: SettingsRecord
  let workspace: FolioWorkspace
  let window: FolioWindowModel
  @Environment(FolioServices.self) private var services
  @State private var name: SavedText
  @State private var isChoosingIcon = false
  /// What Quick Note can begin with.
  @State private var templates = ReadObserver<[TemplateSummary]>()
  @FocusState private var isNaming: Bool

  init(settings: SettingsRecord, workspace: FolioWorkspace, window: FolioWindowModel) {
    self.settings = settings
    self.workspace = workspace
    self.window = window
    _name = State(
      initialValue: SavedText(settings.name) { text in
        try await WorkspaceSettings(workspace).update { $0.name = text }
      } fail: { error in
        window.failure = FolioErrors.presented(error)
      })
  }

  var body: some View {
    Section {
      LabeledContent {
        TextField(text: $name.text, prompt: Text(verbatim: PageWords.workspace).shadowPrompt()) { Text("Workspace Name", tableName: "Settings") }
          .labelsHidden()
          .multilineTextAlignment(.trailing)
          .focused($isNaming)
          .onSubmit { Task { await name.save() } }
          .accessibilityIdentifier(SettingsAccessibilityID.generalName)
      } label: {
        Text("Workspace Name", tableName: "Settings").accessibilityHidden(true)
      }
      .onChange(of: settings.name) { _, stored in name.hear(stored) }
      .onChange(of: isNaming) { if !isNaming { Task { await name.save() } } }
      .onDisappear { Task { await name.save() } }
      HStack {
        Text("Icon", tableName: "Settings").accessibilityHidden(true)
        Spacer()
        Button {
          isChoosingIcon = true
        } label: {
          if settings.icon != nil || settings.hasUnknownIcon {
            PageIconView(icon: settings.icon, variant: .folder, side: Spacing.space6, isNewer: settings.hasUnknownIcon)
              .accessibilityLabel(Text("Change Icon", tableName: "Settings"))
              .accessibilityValue(settings.hasUnknownIcon ? Text(NewerVersion.name) : Text(verbatim: ""))
          } else {
            Text("Add Icon", tableName: "Settings")
          }
        }
        .accessibilityIdentifier(SettingsAccessibilityID.generalIcon)
      }
      .sheet(isPresented: $isChoosingIcon) { IconSheet(owner: .workspace).environment(services).shadowTheme() }
      Picker(selection: quickNote) {
        Text("Empty Page", tableName: "Settings").tag(TemplateID?.none)
        if let templates = templates.state.value, !templates.isEmpty {
          Divider()
          ForEach(templates) { Text(verbatim: PageWords.title($0.name)).tag(TemplateID?.some($0.id)) }
        }
      } label: {
        VStack(alignment: .leading, spacing: Spacing.space05) {
          Text("Quick Note Starts With", tableName: "Settings")
          if let templates = templates.state.value {
            Text(verbatim: SettingsWords.quickNote(settings.quickNoteTemplate, among: templates)).shadowFont(.footnote).foregroundStyle(ShadowColor.textSecondary)
          }
        }
      }
      .accessibilityIdentifier(SettingsAccessibilityID.generalQuickNote)
      .task { await templates.run { services.workspace.observe([.template]) { try TemplateList.load(in: $0).pages } } }
      Picker(selection: weekStart) {
        Text("As on This Device", tableName: "Settings").tag(Int?.none)
        Divider()
        ForEach(1...7, id: \.self) { day in Text(verbatim: WeekStartNames.name(of: day)).tag(Int?.some(day)) }
      } label: {
        Text("Weeks Start On", tableName: "Settings")
      }
      .accessibilityIdentifier(SettingsAccessibilityID.generalWeekStart)
    } footer: {
      ShadowSectionFooter(Text("These are the same on all your devices.", tableName: "Settings"))
    }
  }

  /// A template that is not there counts as none, as it does for Quick Note itself.
  private var quickNote: Binding<TemplateID?> {
    Binding {
      templates.state.value?.first { $0.id == settings.quickNoteTemplate }?.id
    } set: { template in
      let workspace = services.workspace
      window.perform { try await WorkspaceSettings(workspace).update { $0.quickNoteTemplate = template } }
    }
  }

  private var weekStart: Binding<Int?> {
    Binding {
      settings.weekStart
    } set: { day in
      window.perform { [workspace] in try await WorkspaceSettings(workspace).update { $0.weekStart = day } }
    }
  }
}

private struct AppearanceSection: View {
  @AppStorage(AppAppearance.key) private var appearance = AppAppearance.system

  var body: some View {
    Section {
      Picker(selection: $appearance) {
        ForEach(AppAppearance.allCases, id: \.self) { choice in
          Text(choice.title).tag(choice).accessibilityIdentifier(SettingsAccessibilityID.appearanceOption(choice.rawValue))
        }
      } label: {
        Text("Appearance", tableName: "Settings")
      }
      .pickerStyle(.segmented)
      .labelsHidden()
      .accessibilityIdentifier(SettingsAccessibilityID.generalAppearance)
    } header: {
      Text("Appearance", tableName: "Settings")
    } footer: {
      ShadowSectionFooter(Text("Only on this device.", tableName: "Settings"))
    }
  }
}

nonisolated enum WeekStartNames {
  /// The system names days from Sunday; the workspace counts them from Monday.
  static func name(of day: Int, in calendar: Calendar = .autoupdatingCurrent) -> String {
    let names = calendar.standaloneWeekdaySymbols
    return names.indices.contains(day % 7) ? names[day % 7] : day.formatted()
  }
}
