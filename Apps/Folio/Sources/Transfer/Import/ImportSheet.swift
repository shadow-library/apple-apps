import FolioCore
import Foundation
import ShadowAppShell
import ShadowDesignSystem
import SwiftUI

/// Pages from other apps and from files of this one: chosen, looked through, added, and taken back if they were not what the owner wanted.
struct ImportSheet: View {
  let files: [URL]
  @State private var model = ImportModel()
  @State private var work = SheetWork()
  @Environment(FolioServices.self) private var services
  @Environment(FolioWindowModel.self) private var window
  @Environment(\.dismiss) private var dismiss

  var body: some View {
    ZStack {
      if case .restoring(let file) = model.phase { RestoreSheet(file: file) } else { sheet }
    }
    .task { if model.phase == .choosing { model.read(files, in: services.workspace) } }
    .onChange(of: holdsWindow, initial: true) { _, holds in window.navigator.isSheetBusy = holds }
    .onChange(of: model.phase) { _, phase in announce(phase) }
    .onChange(of: model.isRereading) { _, isRereading in if !isRereading { announce(model.phase) } }
    .onDisappear { model.close() }
  }

  /// A menu or a file that arrives must not put another sheet in the place of one that has something to lose.
  private var holdsWindow: Bool {
    switch model.phase {
    case .reading, .review, .importing, .restoring: true
    case .choosing, .failed, .done: work.isBusy
    }
  }

  private var sheet: some View {
    content
      .frame(maxWidth: .infinity, maxHeight: .infinity)
      .frame(height: ImportMetrics.height)
      .shadowSheetHeader(title, subtitle: subtitle, contentInsets: .none, cancel: cancel, confirm: confirm)
      .shadowSheetStyle(.form)
      .interactiveDismissDisabled(model.isBusy || work.isBusy)
      .failureAlert(work)
  }

  @ViewBuilder
  private var content: some View {
    switch model.phase {
    case .choosing, .restoring: ImportChooser(choose: { model.read($0, in: services.workspace) }, refuse: model.refuse)
    case .reading: working(Text("Looking into your files", tableName: "Import"))
    case .importing:
      working(model.isStopping ? Text("Taking back what was added", tableName: "Import") : Text("Importing your files", tableName: "Import"))
    case .review: if let draft = model.draft { ImportReview(model: model, draft: draft) }
    case .failed: failed
    case .done: if let result = model.result { ImportDone(result: result, findings: model.leftOut, undo: undo, isUndoing: work.isBusy) }
    }
  }

  private func working(_ title: Text) -> some View {
    TransferProgressView(title: title, step: model.step, isStopping: model.isStopping, identifier: ImportAccessibilityID.progress)
      .frame(maxWidth: TransferProgressView.width)
      .padding(Spacing.space5)
  }

  private var failed: some View {
    ShadowContentUnavailable(
      Text(verbatim: model.failure?.headline ?? ""), kind: .error, message: model.failure?.detail.map { Text(verbatim: $0) }, identifier: ImportAccessibilityID.failed
    ) {
      if model.canReadAgain {
        Button {
          model.readAgain(in: services.workspace)
        } label: {
          Text("Try Again", tableName: "Import")
        }
        .buttonStyle(.shadowFilled)
        .accessibilityIdentifier(ImportAccessibilityID.failedAgain)
      }
      Button {
        model.chooseAgain()
      } label: {
        Text("Choose Other Files…", tableName: "Import")
      }
      .buttonStyle(.shadowBordered)
      .accessibilityIdentifier(ImportAccessibilityID.failedOthers)
    }
  }

  private var title: Text { model.phase == .importing ? Text("Importing", tableName: "Import") : Text("Import", tableName: "Import") }
  private var subtitle: Text? { model.name.map { Text(verbatim: $0) } }

  private var cancel: ShadowSheetCancel {
    switch model.phase {
    case .importing:
      ShadowSheetCancel(Text("Stop", tableName: "Import"), isDisabled: model.isStopping, identifier: ImportAccessibilityID.importStop, action: model.stop)
    case .done:
      ShadowSheetCancel(Text("Done", tableName: "Import"), systemImage: "checkmark", isDisabled: work.isBusy, identifier: ImportAccessibilityID.doneClose) { dismiss() }
    case .choosing, .restoring: cancel(ImportAccessibilityID.chooseCancel)
    case .reading: cancel(ImportAccessibilityID.readCancel)
    case .failed: cancel(ImportAccessibilityID.failedCancel)
    case .review: cancel(ImportAccessibilityID.reviewCancel)
    }
  }

  private func cancel(_ identifier: String) -> ShadowSheetCancel { ShadowSheetCancel(Text("Cancel", tableName: "Import"), identifier: identifier) { dismiss() } }

  private var confirm: ShadowSheetConfirm? {
    switch model.phase {
    case .review:
      ShadowSheetConfirm(
        Text("Import", tableName: "Import"), systemImage: "square.and.arrow.down", isDisabled: !model.canImport, submitShortcut: true,
        identifier: ImportAccessibilityID.reviewImport
      ) { model.start(in: services) }
    case .done:
      ShadowSheetConfirm(Text("Open", tableName: "Import"), systemImage: "arrow.up.forward", isDisabled: work.isBusy, identifier: ImportAccessibilityID.doneOpen, action: open)
    default: nil
    }
  }

  private func open() {
    guard let result = model.result else { return }
    let takeBack = ImportTakeBack(services: services, window: window, result: result)
    services.library.setOpen(true, [result.container.parent, result.roots.count == 1 ? result.roots.first : nil].compactMap(\.self))
    dismiss()
    window.navigator.open(result.place)
    window.say(
      LocalizedStringResource("Import complete", table: "Import"), systemImage: "checkmark",
      action: ShadowToastButton(LocalizedStringResource("Undo Import", table: "Import"), identifier: ImportAccessibilityID.toastTakeBack) { takeBack.perform() })
  }

  private func undo() {
    guard let result = model.result else { return }
    let takeBack = ImportTakeBack(services: services, window: window, result: result)
    work.finish {
      try await takeBack()
      dismiss()
    }
  }

  private func announce(_ phase: ImportModel.Phase) {
    let words: String? =
      switch phase {
      case .review where model.failure != nil: model.failure?.headline
      case .review where model.isNothingAdded: String(localized: "The import was stopped", table: "Import")
      case .review: model.draft.map { $0.isEmpty ? String(localized: "Nothing to import", table: "Import") : ImportWords.summary(of: $0.totals) }
      case .failed: model.failure?.headline
      case .done: String(localized: "Import complete", table: "Import")
      case .choosing, .reading, .importing, .restoring: nil
      }
    if let words { AccessibilityNotification.Announcement(words).post() }
  }
}

/// Undoes an import that is done, from its sheet or once its pages have been looked at.
private struct ImportTakeBack {
  let services: FolioServices
  let window: FolioWindowModel
  let result: ImportResult

  func perform() { window.perform(ImportErrors.headline) { try await self() } }

  func callAsFunction() async throws {
    for page in result.roots { await services.editors.flush(page) }
    let undo = ImportUndo(workspace: services.workspace, result: result)
    let taken = try await undo.undo()
    window.say(
      taken.pages.isEmpty
        ? LocalizedStringResource("The import was undone.", table: "Import") : LocalizedStringResource("The import was undone. Its pages are in the trash.", table: "Import"),
      systemImage: "arrow.uturn.backward",
      action: taken.isEmpty
        ? nil
        : ShadowToastButton(LocalizedStringResource("Undo", table: "Import"), identifier: ImportAccessibilityID.toastUndo) {
          window.perform(ImportErrors.headline) { try await undo.redo(taken) }
        })
  }
}
