import FolioCore
import Foundation
import ShadowAppShell
import ShadowDesignSystem
import ShadowSyncRuntime
import SwiftUI

/// Restores a backup file: into an empty workspace exactly as it was, otherwise as a copy in a new folder. It needs nothing but the services, so it can also be shown
/// before there is a window onto the workspace. `onFinish` is called once the sheet goes away after a backup was restored.
struct RestoreSheet: View {
  let file: URL
  let onFinish: () -> Void
  @Environment(FolioServices.self) private var services

  init(file: URL, onFinish: @escaping () -> Void = {}) {
    self.file = file
    self.onFinish = onFinish
  }

  var body: some View { RestoreContent(file: file, services: services, onFinish: onFinish) }
}

private struct RestoreContent: View {
  private struct SyncMark: Equatable {
    let status: SyncStatus
    let hasStarted: Bool
  }

  let onFinish: () -> Void
  @State private var model: RestoreModel
  @State private var hasFinished = false
  @Environment(FolioServices.self) private var services
  @Environment(FolioNavigator.self) private var navigator: FolioNavigator?
  @Environment(\.openWindow) private var openWindow
  @Environment(\.dismiss) private var dismiss
  @AppStorage(OnboardingAnswer.key) private var answer: String?

  init(file: URL, services: FolioServices, onFinish: @escaping () -> Void) {
    self.onFinish = onFinish
    _model = State(initialValue: RestoreModel(file: file, services: services))
  }

  var body: some View {
    content
      .frame(maxWidth: .infinity, maxHeight: .infinity)
      .shadowSheetHeader(
        Text("Restore a Backup", tableName: "Transfer"), subtitle: Text(verbatim: model.fileName), contentInsets: .none, cancel: cancel, confirm: confirm
      )
      #if os(macOS)
        .frame(width: 480, height: 460)
        .shadowSheetStyle(.partial)
      #else
        .shadowSheetStyle(.full)
      #endif
      .interactiveDismissDisabled(model.isBusy)
      .task(id: model.attempt) { await model.check() }
      .task(id: SyncMark(status: services.sync.status, hasStarted: services.sync.hasStarted)) { await model.placeAgain() }
      .onChange(of: isDone) { _, isDone in if isDone { AccessibilityNotification.Announcement(String(localized: "Backup restored", table: "Transfer")).post() } }
      .onDisappear {
        guard isDone, !hasFinished else { return }
        hasFinished = true
        onFinish()
      }
  }

  @ViewBuilder
  private var content: some View {
    switch model.phase {
    case .checking: working(Text("Looking into the backup", tableName: "Transfer"))
    case .restoring: working(Text("Restoring your backup", tableName: "Transfer"))
    case .unusable(let failure): unusable(failure)
    case .ready: RestoreForm(model: model, failure: nil)
    case .failed(let failure): RestoreForm(model: model, failure: failure)
    case .done(let outcome): RestoredView(outcome: outcome, summary: model.summary, folder: model.folderTitle)
    }
  }

  private func working(_ title: Text) -> some View {
    TransferProgressView(title: title, step: model.step, isStopping: model.isStopping, identifier: TransferAccessibilityID.restoreProgress)
      .frame(maxWidth: TransferProgressView.width)
      .padding(Spacing.space5)
  }

  private func unusable(_ failure: RestoreModel.Failure) -> some View {
    ShadowContentUnavailable(
      Text("This file can’t be restored", tableName: "Transfer"), kind: .error, message: failure.error.text, identifier: TransferAccessibilityID.restoreUnusable
    ) {
      Button {
        model.checkAgain()
      } label: {
        Text("Try Again", tableName: "Transfer")
      }
      .buttonStyle(.shadowBordered)
      .accessibilityIdentifier(TransferAccessibilityID.restoreCheckAgain)
    }
  }

  private var isDone: Bool { if case .done = model.phase { true } else { false } }

  private var cancel: ShadowSheetCancel {
    if isDone {
      return ShadowSheetCancel(Text("Done", tableName: "Transfer"), systemImage: "checkmark", identifier: TransferAccessibilityID.restoreDone) { dismiss() }
    }
    return ShadowSheetCancel(Text("Cancel", tableName: "Transfer"), isDisabled: model.isStopping, identifier: TransferAccessibilityID.restoreCancel) {
      if model.isBusy { model.stop() } else { dismiss() }
    }
  }

  private var confirm: ShadowSheetConfirm? {
    switch model.phase {
    case .ready, .failed, .restoring, .checking:
      ShadowSheetConfirm(
        model.placement == .exactly || model.placement == nil ? Text("Restore", tableName: "Transfer") : Text("Restore as a Copy", tableName: "Transfer"),
        isDisabled: model.isBusy || model.placement == nil, identifier: TransferAccessibilityID.restoreConfirm
      ) {
        model.restore()
      }
    case .unusable: nil
    case .done(let outcome):
      if case .copied(let content) = outcome, let folder = content.roots.first, canOpen {
        ShadowSheetConfirm(Text("Open", tableName: "Transfer"), systemImage: "arrow.forward", identifier: TransferAccessibilityID.restoreOpen) { open(folder) }
      } else {
        nil
      }
    }
  }

  /// Settings on the Mac has no page of its own to go to, and before onboarding is over there is no window to open.
  private var canOpen: Bool {
    #if os(macOS)
      navigator != nil || answer != nil
    #else
      navigator != nil
    #endif
  }

  private func open(_ page: PageID) {
    if let navigator { navigator.open(.page(page)) } else { openWindow(id: FolioApp.pageWindow, value: FolioPlace.page(page)) }
    dismiss()
  }
}

/// What the backup holds and where it will go.
private struct RestoreForm: View {
  let model: RestoreModel
  let failure: RestoreModel.Failure?

  var body: some View {
    Form {
      if let failure {
        Section {
          ShadowCallout(
            Text("The backup was not restored", tableName: "Transfer"), message: message(of: failure), intent: .danger, identifier: TransferAccessibilityID.restoreFailed)
        }
      }
      if let placement = model.placement { destination(placement) }
      if let summary = model.summary {
        BackupContents(summary: summary)
        warnings(summary)
      }
    }
    .formStyle(.grouped)
    .scrollContentBackground(.hidden)
  }

  private func message(of failure: RestoreModel.Failure) -> Text {
    let error = failure.error.text
    return switch failure.note {
    case .nothingChanged: Text("Nothing in your workspace was changed. \(error)", tableName: "Transfer")
    case .noSafetyBackup: Text("Your workspace could not be backed up first, so nothing was changed. \(error)", tableName: "Transfer")
    case nil: error
    }
  }

  private func destination(_ placement: RestoreModel.Placement) -> some View {
    Section {
      if model.placementChanged {
        ShadowCallout(
          Text("Your workspace is not empty anymore", tableName: "Transfer"),
          message: Text("Something was added while this was open, so the backup can now only come in as a copy.", tableName: "Transfer"), intent: .warning,
          identifier: TransferAccessibilityID.restoreChanged)
      }
      Label {
        VStack(alignment: .leading, spacing: Spacing.space2) {
          switch placement {
          case .exactly:
            Text("Your workspace is empty, so it becomes exactly what it was when this backup was made.", tableName: "Transfer")
          case .copy, .copyWhileSyncLooks, .copyWhileSyncIsStuck:
            Text("Everything comes in as a copy, in a new folder named “\(model.folderTitle)”. Nothing you have now is changed or replaced.", tableName: "Transfer")
          }
          Group {
            switch placement {
            case .exactly: Text("Its trash, earlier versions and settings come back too.", tableName: "Transfer")
            case .copy: Text("A backup of your workspace as it is now is made first. Earlier versions and what was in the trash stay in the file.", tableName: "Transfer")
            case .copyWhileSyncLooks:
              Text(
                "Sync is still looking for pages from your other devices. Wait for it to finish, and an empty workspace can become exactly what this backup holds.",
                tableName: "Transfer")
            case .copyWhileSyncIsStuck:
              Text("Sync needs your attention, so this device can’t tell whether your workspace is empty. That is why nothing is replaced.", tableName: "Transfer")
            }
          }
          .shadowFont(.footnote)
          .foregroundStyle(ShadowColor.textSecondary)
        }
      } icon: {
        Image(systemName: placement == .exactly ? "arrow.counterclockwise" : "folder.badge.plus").foregroundStyle(.tint)
      }
      .accessibilityElement(children: .combine)
      .accessibilityIdentifier(TransferAccessibilityID.restoreDestination(placement.key))
    }
  }

  @ViewBuilder
  private func warnings(_ summary: BackupSummary) -> some View {
    if summary.listed > 0 {
      Section {
        ShadowCallout(
          Text("Attachments are listed, not included", tableName: "Transfer"),
          message: Text(
            "This backup was made automatically on a device. It names \(summary.listed) attachments, and each comes back only if your workspace still holds it.",
            tableName: "Transfer"),
          intent: .warning, systemImage: "paperclip", identifier: TransferAccessibilityID.restoreListed)
      }
    }
    NewerChangesNote(summary: summary)
    if !summary.missing.isEmpty {
      Section {
        LeftOutNames(
          Text("\(summary.missing.count) attachments were missing when it was made", tableName: "Transfer"), names: summary.missing.map(\.name),
          identifier: TransferAccessibilityID.restoreMissing)
      }
    }
  }
}

/// Says that a backup is not all that the workspace held when it was made.
private struct NewerChangesNote: View {
  let summary: BackupSummary

  var body: some View {
    if summary.newerChanges > 0 {
      Section {
        ShadowCallout(
          Text("Some newer changes are not in it", tableName: "Transfer"),
          message: Text(
            "When this backup was made, the workspace held \(summary.newerChanges) changes from a newer version of Shadow Folio, which it could not read.", tableName: "Transfer"),
          intent: .warning, identifier: TransferAccessibilityID.restoreNewer)
      }
    }
  }
}

/// What a backup says about itself.
struct BackupContents: View {
  let summary: BackupSummary

  var body: some View {
    Section {
      LabeledContent {
        Text(summary.created, format: .dateTime.day().month(.wide).year().hour().minute())
      } label: {
        Text("Date", tableName: "Transfer")
      }
      .accessibilityIdentifier(TransferAccessibilityID.contentsDate)
      if !summary.workspaceName.isEmpty {
        LabeledContent {
          Text(verbatim: summary.workspaceName)
        } label: {
          Text("Workspace", tableName: "Transfer")
        }
      }
      CountRow(summary.counts.pages, Text("Pages", tableName: "Transfer"))
      CountRow(summary.counts.databases, Text("Databases", tableName: "Transfer"))
      CountRow(summary.counts.rows, Text("Rows", tableName: "Transfer"))
      CountRow(summary.counts.templates, Text("Templates", tableName: "Transfer"))
      if summary.files > 0 {
        LabeledContent {
          Text(verbatim: "\(summary.files.formatted()) \u{B7} \(Int64(summary.fileBytes).formatted(.byteCount(style: .file)))")
        } label: {
          Text("Attachments", tableName: "Transfer")
        }
      }
      CountRow(summary.counts.versions, Text("Versions", tableName: "Transfer"))
      CountRow(summary.counts.trashed, Text("In the trash", tableName: "Transfer"))
    } header: {
      Text("In this backup", tableName: "Transfer")
    }
  }
}

/// What was brought back, and what was not.
private struct RestoredView: View {
  let outcome: RestoreModel.Outcome
  let summary: BackupSummary?
  let folder: String

  var body: some View {
    Form {
      Section {
        Label {
          VStack(alignment: .leading, spacing: Spacing.space1) {
            title.shadowFont(.headline)
            message.shadowFont(.subheadline).foregroundStyle(ShadowColor.textSecondary)
          }
        } icon: {
          Image(systemName: "checkmark.circle.fill").foregroundStyle(ShadowColor.successText)
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier(TransferAccessibilityID.restoreOutcome(outcome.key))
        if case .copied(let content) = outcome { CountRow(content.pages, Text("Pages", tableName: "Transfer")) }
      }
      if let summary { NewerChangesNote(summary: summary) }
      if !missing.isEmpty {
        Section {
          LeftOutNames(
            Text("\(missing.count) attachments could not be brought back", tableName: "Transfer"), names: missing.map(\.name), identifier: TransferAccessibilityID.restoreMissing)
        } footer: {
          ShadowSectionFooter(Text("Their places in the pages are kept, and show the file as unavailable.", tableName: "Transfer"))
        }
      }
      if let leftOut, leftOut.versions + leftOut.trashed + leftOut.conflicts > 0 {
        Section {
          CountRow(leftOut.versions, Text("Versions", tableName: "Transfer"))
          CountRow(leftOut.trashed, Text("In the trash", tableName: "Transfer"))
          CountRow(leftOut.conflicts, Text("Conflicts", tableName: "Transfer"))
        } header: {
          Text("Stayed in the backup", tableName: "Transfer")
        } footer: {
          ShadowSectionFooter(Text("The file still holds them. Only an empty workspace takes them back.", tableName: "Transfer"))
        }
      }
    }
    .formStyle(.grouped)
    .scrollContentBackground(.hidden)
  }

  private var title: Text {
    switch outcome {
    case .exactly: Text("Your workspace is back", tableName: "Transfer")
    case .copied: Text("Your backup is in a new folder", tableName: "Transfer")
    }
  }

  private var message: Text {
    switch outcome {
    case .exactly(let restored): Text(verbatim: BackupWords.restored(restored))
    case .copied: Text("“\(folder)” is the last one in your workspace.", tableName: "Transfer")
    }
  }

  private var missing: [MissingAttachment] {
    switch outcome {
    case .exactly(let restored): restored.missing
    case .copied(let content): content.missing
    }
  }

  private var leftOut: CopiedContent.LeftOut? { if case .copied(let content) = outcome { content.leftOut } else { nil } }
}
