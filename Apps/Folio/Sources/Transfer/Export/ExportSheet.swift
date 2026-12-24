import ShadowAppShell
import ShadowDesignSystem
import SwiftUI

/// Makes a file of pages, a database or the whole workspace, to save, share or print.
struct ExportSheet: View {
  let scope: ExportRequest
  @Environment(FolioServices.self) private var services

  var body: some View { ExportContent(request: scope, services: services) }
}

private struct ExportContent: View {
  @State private var model: ExportModel
  @Environment(\.dismiss) private var dismiss

  init(request: ExportRequest, services: FolioServices) {
    _model = State(initialValue: ExportModel(request: request, services: services))
  }

  var body: some View {
    content
      .frame(maxWidth: .infinity, maxHeight: .infinity)
      .shadowSheetHeader(title, subtitle: model.subject.map { Text(verbatim: $0.title) }, contentInsets: .none, cancel: cancel, confirm: confirm)
      #if os(macOS)
        .frame(width: 500, height: 520)
        .shadowSheetStyle(.partial)
      #else
        .shadowSheetStyle(.full)
      #endif
      .interactiveDismissDisabled(model.isWorking)
      .task(id: model.question) { await model.look() }
      .onChange(of: isDone) { _, isDone in if isDone { AccessibilityNotification.Announcement(String(localized: "Your file is ready", table: "Transfer")).post() } }
      .onDisappear { model.leave() }
  }

  private var isPrinting: Bool { if case .print = model.request { true } else { false } }

  private var title: Text {
    if isPrinting { return Text("Print", tableName: "Transfer") }
    return model.request == .workspace ? Text("Export Workspace", tableName: "Transfer") : Text("Export", tableName: "Transfer")
  }

  @ViewBuilder
  private var content: some View {
    switch model.phase {
    case .opening: ShadowLoading(Text("Looking through your pages", tableName: "Transfer"))
    case .unusable(let failure): unusable(failure)
    case .ready: ExportForm(model: model, failure: nil)
    case .failed(let failure): ExportForm(model: model, failure: failure)
    case .working:
      TransferProgressView(title: workingTitle, step: model.step, isStopping: model.isStopping, identifier: TransferAccessibilityID.exportProgress)
        .frame(maxWidth: TransferProgressView.width)
        .padding(Spacing.space5)
    case .done(let outcome): ExportedView(outcome: outcome, isLandscape: model.choices.sheet.isLandscape, printsAtOnce: isPrinting)
    }
  }

  private var workingTitle: Text {
    if isPrinting { return Text("Getting ready to print", tableName: "Transfer") }
    return model.choices.kind == .backup ? Text("Making a backup", tableName: "Transfer") : Text("Making your file", tableName: "Transfer")
  }

  private func unusable(_ failure: PresentedError) -> some View {
    ShadowContentUnavailable(
      Text("This can’t be exported", tableName: "Transfer"), kind: .error, message: failure.text, identifier: TransferAccessibilityID.exportUnusable
    ) {
      Button {
        model.lookAgain()
      } label: {
        Text("Try Again", tableName: "Transfer")
      }
      .buttonStyle(.shadowBordered)
      .accessibilityIdentifier(TransferAccessibilityID.exportLookAgain)
    }
  }

  private var isDone: Bool { if case .done = model.phase { true } else { false } }

  private var cancel: ShadowSheetCancel {
    if isDone {
      return ShadowSheetCancel(Text("Done", tableName: "Transfer"), systemImage: "checkmark", identifier: TransferAccessibilityID.exportDone) { dismiss() }
    }
    return ShadowSheetCancel(Text("Cancel", tableName: "Transfer"), isDisabled: model.isStopping, identifier: TransferAccessibilityID.exportCancel) {
      if model.isWorking { model.stop() } else { dismiss() }
    }
  }

  private var confirm: ShadowSheetConfirm? {
    switch model.phase {
    case .done, .unusable: nil
    case .opening, .ready, .working, .failed:
      ShadowSheetConfirm(
        isPrinting ? Text("Print…", tableName: "Transfer") : Text("Export", tableName: "Transfer"), systemImage: isPrinting ? "printer" : "checkmark",
        isDisabled: !model.canExport, identifier: TransferAccessibilityID.exportConfirm
      ) {
        model.export()
      }
    }
  }
}
