import FolioCore
import ShadowAppShell
import ShadowDesignSystem
import ShadowSyncRuntime
import SwiftUI

/// Deletes the workspace on this device after the owner has read what goes and what stays, agreed to both and typed the word.
struct DeleteWorkspacePage: View {
  @Environment(FolioServices.self) private var services
  @Environment(FolioWindowModel.self) private var window
  @Environment(WorkspaceDeletion.self) private var deletion: WorkspaceDeletion?
  #if os(macOS)
    @Environment(\.dismissWindow) private var dismissWindow
  #endif
  @State private var draft = DeletionDraft()
  @State private var isAsking = false
  @State private var statistics: WorkspaceStatistics?
  @State private var unsent = 0
  @FocusState private var isTyping: Bool

  var body: some View {
    Form {
      contents
      backup
      stays
      confirmation
    }
    .settingsForm()
    .scrollDismissesKeyboard(.interactively)
    .disabled(deletion?.isRunning == true)
    .task { statistics = try? await services.workspace.read { try WorkspaceStatistics.load(in: $0) } }
    .task(id: services.sync.status) { unsent = await services.sync.runtime?.runRecord.unsentWrites ?? 0 }
    .shadowConfirmationDialog(Text("Delete this workspace now?", tableName: "Settings"), isPresented: $isAsking, titleVisibility: .visible) {
      Button(role: .destructive) {
        delete()
      } label: {
        Text("Delete Workspace", tableName: "Settings")
      }
      .shadowDestructiveDialogAction()
      .accessibilityIdentifier(SettingsAccessibilityID.deleteDialogDelete)
      Button(role: .cancel) {
      } label: {
        Text("Keep Workspace", tableName: "Settings")
      }
      .shadowDialogCancelAction()
      .accessibilityIdentifier(SettingsAccessibilityID.deleteDialogKeep)
    } message: {
      Text("It starts at once and can’t be stopped or undone.", tableName: "Settings")
    }
  }

  private var contents: some View {
    Section {
      Text(
        "Everything in your workspace is deleted from this device: every page, database, attachment, template and version, the trash and the automatic backups.",
        tableName: "Settings"
      )
      .accessibilityIdentifier(SettingsAccessibilityID.deleteTerms)
      if let statistics {
        LabeledContent {
          Text(statistics.pages + statistics.folders + statistics.databases + statistics.rows, format: .number)
        } label: {
          Text("Pages, databases and rows", tableName: "Settings")
        }
        LabeledContent {
          Text(statistics.attachments, format: .number)
        } label: {
          Text("Attachments", tableName: "Settings")
        }
      }
    } header: {
      Text("What goes", tableName: "Settings")
    }
  }

  private var backup: some View {
    Section {
      if let warning {
        ShadowCallout(Text("Not everything is in your storage", tableName: "Settings"), message: warning, intent: .warning, identifier: SettingsAccessibilityID.deleteUnsent)
      }
      NavigationLink(value: FolioPlace.settingsPage(.backups)) { Text("Save a Backup First", tableName: "Settings") }
        .accessibilityIdentifier(SettingsAccessibilityID.deleteBackup)
    } footer: {
      ShadowSectionFooter(
        Text("A backup holds everything that is on this device, attachments too, and makes an empty workspace exactly what it was. Keep it outside the app.", tableName: "Settings")
      )
    }
  }

  private var stays: some View {
    Section {
      if services.sync.status == .off {
        fact(
          Text("Backups and exported files", tableName: "Settings"), Text("What you saved or shared stays where you put it.", tableName: "Settings"))
      } else {
        fact(
          Text("Your other devices", tableName: "Settings"),
          Text("They keep the workspace and go on syncing. Sync is turned off on this device first, so the deletion never reaches them.", tableName: "Settings"))
        fact(
          Text("The copy in your storage", tableName: "Settings"),
          Text(
            "It stays, encrypted. Connect the same storage again and the workspace comes back. To be rid of it, delete it with the storage’s own tools after you are done on every device.",
            tableName: "Settings"))
        fact(
          Text("The keys in your keychain", tableName: "Settings"), Text("Your other devices need them to read the storage.", tableName: "Settings"))
        fact(
          Text("Backups and exported files", tableName: "Settings"), Text("What you saved or shared stays where you put it.", tableName: "Settings"))
      }
    } header: {
      Text("What stays", tableName: "Settings")
    }
  }

  private var confirmation: some View {
    Section {
      Toggle(isOn: agreed(.gone)) { Text("Everything on this device will be gone for good.", tableName: "Settings") }
        .accessibilityIdentifier(SettingsAccessibilityID.deleteAgreeGone)
      Toggle(isOn: agreed(.others)) {
        if services.sync.status == .off {
          Text("There is no copy of it unless I saved one.", tableName: "Settings")
        } else {
          Text("The copy in my storage and on my other devices stays.", tableName: "Settings")
        }
      }
      .accessibilityIdentifier(SettingsAccessibilityID.deleteAgreeOthers)
      TextField(text: $draft.typed, prompt: Text(verbatim: DeletionDraft.word).shadowPrompt()) { Text("Type \(DeletionDraft.word) to confirm", tableName: "Settings") }
        .autocorrectionDisabled()
        #if os(iOS)
          .textInputAutocapitalization(.characters)
        #endif
        .focused($isTyping)
        .onSubmit { if draft.isComplete() { isAsking = true } }
        .accessibilityIdentifier(SettingsAccessibilityID.deleteTyped)
      Button(role: .destructive) {
        isTyping = false
        isAsking = true
      } label: {
        HStack(spacing: Spacing.space2) {
          Text("Delete Workspace…", tableName: "Settings")
          if deletion?.isRunning == true { ProgressView().controlSize(.small) }
        }
      }
      .disabled(!draft.isComplete() || deletion == nil)
      .accessibilityIdentifier(SettingsAccessibilityID.deleteConfirm)
    } header: {
      Text("Confirm", tableName: "Settings")
    } footer: {
      // The Mac shows the field's label beside it.
      #if os(iOS)
        ShadowSectionFooter(Text("Type \(DeletionDraft.word) to confirm", tableName: "Settings")).accessibilityHidden(true)
      #endif
    }
  }

  /// While sync cannot say that all is sent, this device may hold the only copy of something.
  private var warning: Text? {
    switch services.sync.status {
    case .off: nil
    case .upToDate where unsent == 0: nil
    case .upToDate, .syncing: Text("Sync is still sending changes from this device. Wait until it is up to date, or they are lost.", tableName: "Settings")
    case .attentionNeeded: Text("Sync needs your attention. Changes made on this device may not have been sent, and would be lost.", tableName: "Settings")
    }
  }

  private func fact(_ title: Text, _ message: Text) -> some View {
    VStack(alignment: .leading, spacing: Spacing.space1) {
      title.foregroundStyle(ShadowColor.textPrimary)
      message.shadowFont(.footnote).foregroundStyle(ShadowColor.textSecondary)
    }
    .accessibilityElement(children: .combine)
  }

  private func agreed(_ statement: DeletionDraft.Statement) -> Binding<Bool> {
    Binding(get: { draft.agreed.contains(statement) }, set: { draft.set(statement, $0) })
  }

  private func delete() {
    guard let deletion, draft.isComplete() else { return }
    Task {
      do throws(WorkspaceDeletionError) {
        try await deletion.delete()
        #if os(macOS)
          // They show pages of a workspace that is gone.
          dismissWindow(id: FolioApp.pageWindow)
        #endif
      } catch {
        window.failure = PresentedError(headline: error.headline, detail: error.code)
      }
    }
  }
}
