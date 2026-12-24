import FolioCore
import Foundation
import ShadowAppShell
import ShadowDesignSystem
import SwiftUI
import UniformTypeIdentifiers

#if os(macOS)
  import AppKit
#endif

/// Backups the owner keeps where they like, and the ones this device makes by itself.
struct BackupsView: View {
  @Environment(FolioServices.self) private var services

  var body: some View { BackupsContent(services: services) }
}

private struct BackupsContent: View {
  private struct Restoring: Identifiable {
    let file: URL
    var id: URL { file }
  }

  @State private var model: BackupsModel
  @State private var restoring: Restoring?
  @State private var isPicking = false
  @State private var deleting: SafetyBackups.Entry?
  @Environment(FolioServices.self) private var services

  init(services: FolioServices) {
    _model = State(initialValue: BackupsModel(services: services))
  }

  var body: some View {
    Form {
      byHand
      restore
      automatic
      list
    }
    .formStyle(.grouped)
    .navigationTitle(Text("Backups", tableName: "Transfer"))
    .shadowScreen(.pushed)
    .task(id: [services.backups.revision, model.attempt]) { await model.load() }
    .onDisappear { model.leave() }
    .interactiveDismissDisabled(model.making == .working)
    .fileImporter(isPresented: $isPicking, allowedContentTypes: [FinishedFileTypes.Backup.contentType, .zip]) { result in
      switch result {
      case .success(let url): restoring = Restoring(file: url)
      case .failure(let error): if (error as? CocoaError)?.code != .userCancelled { model.failure = TransferErrors.presented(PickedFileError.unavailable, during: .restoring) }
      }
    }
    .sheet(item: $restoring) { restoring in RestoreSheet(file: restoring.file).shadowTheme() }
    .modifier(BackupDialogs(model: model, deleting: $deleting))
  }

  private var byHand: some View {
    Section {
      switch model.making {
      case .idle: backUpButton(Text("Back Up Now…", tableName: "Transfer"))
      case .working:
        TransferProgressView(
          title: Text("Making a backup", tableName: "Transfer"), step: model.step, isStopping: model.isStopping, identifier: TransferAccessibilityID.backupsProgress
        ) { model.stop() }
      case .failed(let failure):
        ShadowCallout(
          Text("The backup was not made", tableName: "Transfer"), message: failure.text, intent: .danger, identifier: TransferAccessibilityID.backupsFailed)
        backUpButton(Text("Try Again", tableName: "Transfer"))
      case .ready(let finished): ready(finished)
      }
    } header: {
      Text("A backup to keep", tableName: "Transfer")
    } footer: {
      Text(
        "One file with everything in your workspace: pages, attachments, versions and the trash. Keep it on another disk or in the cloud. It is not encrypted, so anyone who has the file can read it.",
        tableName: "Transfer")
    }
  }

  private func backUpButton(_ title: Text) -> some View {
    Button {
      model.backUp()
    } label: {
      title
    }
    .buttonStyle(.shadowFilled)
    .accessibilityIdentifier(TransferAccessibilityID.backupsBackUp)
  }

  @ViewBuilder
  private func ready(_ finished: BackupsModel.Finished) -> some View {
    VStack(alignment: .leading, spacing: Spacing.space3) {
      Label {
        VStack(alignment: .leading, spacing: Spacing.space05) {
          Text(verbatim: finished.file.name)
          Text(verbatim: Int64(finished.file.bytes).formatted(.byteCount(style: .file))).shadowFont(.footnote).foregroundStyle(ShadowColor.textSecondary)
        }
      } icon: {
        Image(systemName: "archivebox")
      }
      .accessibilityElement(children: .combine)
      .accessibilityIdentifier(TransferAccessibilityID.backupsReady)
      FinishedFileActions(
        file: finished.file, opensSavePanel: true,
        identifiers: .init(save: TransferAccessibilityID.backupsSave, share: TransferAccessibilityID.backupsShare, failure: TransferAccessibilityID.backupsSaveFailed))
    }
    if !finished.summary.missing.isEmpty {
      LeftOutNames(
        Text("\(finished.summary.missing.count) attachments are not in this backup", tableName: "Transfer"), names: finished.summary.missing.map(\.name),
        identifier: TransferAccessibilityID.backupsMissing)
    }
    if finished.summary.newerChanges > 0 {
      ShadowCallout(
        Text("Some newer changes are not in it", tableName: "Transfer"),
        message: Text("Your workspace holds changes from a newer version of Shadow Folio, which this one can’t read. Update the app for a full backup.", tableName: "Transfer"),
        intent: .warning, identifier: TransferAccessibilityID.backupsNewer)
    }
  }

  private var restore: some View {
    Section {
      Button {
        isPicking = true
      } label: {
        Text("Restore a Backup…", tableName: "Transfer")
      }
      .accessibilityIdentifier(TransferAccessibilityID.backupsRestore)
    } footer: {
      Text("You see what a backup holds before anything is restored.", tableName: "Transfer")
    }
  }

  private var automatic: some View {
    Section {
      Toggle(isOn: Binding(get: { services.backups.isOn }, set: { services.backups.setOn($0) })) { Text("Back up every day", tableName: "Transfer") }
        .accessibilityIdentifier(TransferAccessibilityID.backupsAutomatic)
      if let failure = services.backups.failure {
        ShadowCallout(
          Text("Today’s backup could not be made", tableName: "Transfer"), message: failure.text, intent: .warning, identifier: TransferAccessibilityID.backupsDailyFailed)
        Button {
          services.backups.runIfDue()
        } label: {
          Text("Try Again", tableName: "Transfer")
        }
        .accessibilityIdentifier(TransferAccessibilityID.backupsDailyTryAgain)
      }
    } header: {
      Text("Automatic backups", tableName: "Transfer")
    } footer: {
      Text(
        "This device keeps the last \(SafetyBackups.days) daily backups, one for each of the \(SafetyBackups.weeks) weeks before, and the last \(SafetyBackups.requested) made before a restore and before a large import. They hold every page, but only name the attachments, so one comes back only while your workspace still holds it. They are lost if you lose this device. For real safety, also keep a backup you saved yourself.",
        tableName: "Transfer")
    }
  }

  @ViewBuilder
  private var list: some View {
    if let entries = model.entries {
      if !entries.isEmpty {
        Section {
          ForEach(entries) { entry in
            BackupRow(entry: entry, today: services.day.today) {
              restoring = Restoring(file: entry.url)
            } delete: {
              deleting = entry
            }
          }
        } header: {
          Text("On this device", tableName: "Transfer")
        }
      } else if model.listFailure == nil {
        Section {
          Text("There are no automatic backups yet.", tableName: "Transfer")
            .foregroundStyle(ShadowColor.textSecondary)
            .accessibilityIdentifier(TransferAccessibilityID.backupsEmpty)
        }
      }
    } else if model.listFailure == nil {
      Section { ShadowLoading(Text("Reading the backups on this device", tableName: "Transfer")) }
    }
    if let failure = model.listFailure {
      Section {
        ShadowCallout(
          Text("The backups on this device could not be read", tableName: "Transfer"), message: failure.text, intent: .warning,
          identifier: TransferAccessibilityID.backupsListFailed)
        Button {
          model.loadAgain()
        } label: {
          Text("Try Again", tableName: "Transfer")
        }
        .accessibilityIdentifier(TransferAccessibilityID.backupsListTryAgain)
      }
    }
  }
}

private struct BackupRow: View {
  let entry: SafetyBackups.Entry
  let today: CivilDate
  let restore: () -> Void
  let delete: () -> Void

  var body: some View {
    HStack(spacing: Spacing.space3) {
      VStack(alignment: .leading, spacing: Spacing.space05) {
        Text(verbatim: BackupWords.date(of: entry, today: today))
        Text(verbatim: BackupWords.detail(of: entry)).shadowFont(.footnote).foregroundStyle(ShadowColor.textSecondary)
        if case .unusable(let error) = entry.state {
          Label(title: { Text(verbatim: BackupWords.unusable(error)) }, icon: { Image(systemName: "exclamationmark.triangle") })
            .shadowFont(.footnote)
            .foregroundStyle(ShadowColor.warningText)
        }
      }
      .accessibilityElement(children: .combine)
      .accessibilityIdentifier(TransferAccessibilityID.backup(entry.id))
      Spacer(minLength: Spacing.space2)
      Menu {
        actions
      } label: {
        Label(title: { Text("Backup Actions", tableName: "Transfer") }, icon: { Image(systemName: "ellipsis") })
          .labelStyle(.iconOnly)
          .frame(minWidth: IconButton.side, minHeight: IconButton.side)
          .contentShape(Rectangle())
      }
      .menuIndicator(.hidden)
      .buttonStyle(.borderless)
      .fixedSize()
      .accessibilityIdentifier(TransferAccessibilityID.backupMenu(entry.id))
    }
    .contextMenu { actions }
    #if os(iOS)
      .swipeActions(allowsFullSwipe: false) {
        Button(role: .destructive, action: delete) { Text("Delete", tableName: "Transfer") }
        .accessibilityIdentifier(TransferAccessibilityID.backupSwipeDelete(entry.id))
      }
    #endif
  }

  @ViewBuilder
  private var actions: some View {
    if case .usable(let summary) = entry.state {
      Button(action: restore) { Label(title: { Text("Restore…", tableName: "Transfer") }, icon: { Image(systemName: "arrow.counterclockwise") }) }
        .accessibilityIdentifier(TransferAccessibilityID.backupRestore(entry.id))
      ShareLink(item: BackupWords.file(of: entry, summary), preview: SharePreview(Text(verbatim: BackupWords.name(of: entry, summary)))) {
        Label(title: { Text("Share…", tableName: "Transfer") }, icon: { Image(systemName: "square.and.arrow.up") })
      }
      .accessibilityIdentifier(TransferAccessibilityID.backupShare(entry.id))
    }
    #if os(macOS)
      Button {
        NSWorkspace.shared.activateFileViewerSelecting([entry.url])
      } label: {
        Label(title: { Text("Show in Finder", tableName: "Transfer") }, icon: { Image(systemName: "folder") })
      }
      .accessibilityIdentifier(TransferAccessibilityID.backupReveal(entry.id))
    #endif
    Button(role: .destructive, action: delete) { Label(title: { Text("Delete…", tableName: "Transfer") }, icon: { Image(systemName: "trash") }) }
      .accessibilityIdentifier(TransferAccessibilityID.backupDelete(entry.id))
  }
}

private struct BackupDialogs: ViewModifier {
  let model: BackupsModel
  @Binding var deleting: SafetyBackups.Entry?

  func body(content: Content) -> some View {
    content
      .confirmationDialog(
        Text("Delete this backup?", tableName: "Transfer"), isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }), titleVisibility: .visible,
        presenting: deleting
      ) { entry in
        Button(role: .destructive) {
          model.delete(entry)
        } label: {
          Text("Delete", tableName: "Transfer")
        }
        .shadowDestructiveDialogAction()
        .accessibilityIdentifier(TransferAccessibilityID.backupsDeleteConfirm)
        Button(role: .cancel) {
        } label: {
          Text("Cancel", tableName: "Transfer")
        }
        .shadowDialogCancelAction()
        .accessibilityIdentifier(TransferAccessibilityID.backupsDeleteCancel)
      } message: { _ in
        Text("Your workspace stays as it is. The backup can’t be brought back.", tableName: "Transfer")
      }
      .alert(
        Text(verbatim: model.failure?.headline ?? ""), isPresented: Binding(get: { model.failure != nil }, set: { if !$0 { model.failure = nil } }), presenting: model.failure
      ) { _ in
        Button(role: .cancel) {
        } label: {
          Text("OK", tableName: "Transfer")
        }
        .accessibilityIdentifier(TransferAccessibilityID.backupsFailureOK)
      } message: { failure in
        if let detail = failure.detail { Text(verbatim: detail) }
      }
  }
}

nonisolated enum BackupWords {
  static func date(of entry: SafetyBackups.Entry, today: CivilDate, zone: TimeZone = .current, locale: Locale = .current) -> String {
    let day = DateText.day(CivilDate(entry.created, in: zone), today: today, locale: locale)
    let time = entry.created.formatted(Date.FormatStyle(date: .omitted, time: .shortened, locale: locale, timeZone: zone))
    return "\(day), \(time)"
  }

  static func detail(of entry: SafetyBackups.Entry) -> String {
    let size = Int64(entry.bytes).formatted(.byteCount(style: .file))
    let parts = [reason(entry.reason), pages(entry.state), size]
    return parts.compactMap(\.self).joined(separator: " \u{B7} ")
  }

  static func reason(_ reason: SafetyBackups.Reason) -> String {
    switch reason {
    case .daily: String(localized: "Daily", table: "Transfer")
    case .restore: String(localized: "Before a restore", table: "Transfer")
    case .importing: String(localized: "Before an import", table: "Transfer")
    case .move: String(localized: "Before a change of storage", table: "Transfer")
    }
  }

  /// Leaves nothing out that the screen lists below it.
  static func restored(_ restored: RestoredBackup) -> String {
    let day = restored.summary.created.formatted(.dateTime.day().month(.wide).year())
    guard restored.missing.isEmpty, restored.summary.newerChanges == 0 else {
      return String(localized: "Everything is as it was on \(day), except for what is listed below.", table: "Transfer")
    }
    return String(localized: "Everything is as it was on \(day).", table: "Transfer")
  }

  static func unusable(_ error: FolioError) -> String {
    switch error.reason {
    case .backupNewer: String(localized: "Made by a newer version of Shadow Folio", table: "Transfer")
    case .backupFormat, .backupDamaged, .backupOtherFormat: String(localized: "Damaged, so it can’t be restored", table: "Transfer")
    default: String(localized: "It can’t be read", table: "Transfer")
    }
  }

  static func name(of entry: SafetyBackups.Entry, _ summary: BackupSummary, zone: TimeZone = .current) -> String {
    BackupExporter.fileName(for: summary.workspaceName.isEmpty ? PageWords.workspace : summary.workspaceName, on: CivilDate(entry.created, in: zone))
  }

  static func file(of entry: SafetyBackups.Entry, _ summary: BackupSummary) -> TypedFile<FinishedFileTypes.Backup> {
    TypedFile(file: FinishedFile(url: entry.url, name: name(of: entry, summary), bytes: entry.bytes, in: nil))
  }

  private static func pages(_ state: SafetyBackups.State) -> String? {
    guard case .usable(let summary) = state else { return nil }
    let counts = summary.counts
    return String(localized: "\(counts.pages + counts.databases + counts.rows) pages", table: "Transfer")
  }
}
