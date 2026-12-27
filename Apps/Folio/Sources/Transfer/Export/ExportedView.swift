import FolioCore
import QuickLook
import ShadowDesignSystem
import SwiftUI

/// The finished file, where it can go, and what it could not hold.
struct ExportedView: View {
  let outcome: ExportOutcome
  let isLandscape: Bool
  /// The owner asked to print, not for a file.
  let printsAtOnce: Bool
  @State private var preview: URL?
  @State private var anchor = PrintAnchor()
  @State private var hasPrinted = false
  @State private var printFailed = false
  @State private var printsAsked = 0

  var body: some View {
    Form {
      file
      missing
      warnings
    }
    .formStyle(.grouped)
    .scrollContentBackground(.hidden)
    .quickLookPreview($preview)
    .task {
      guard printsAtOnce, !hasPrinted else { return }
      hasPrinted = true
      // The panel belongs to the button’s window, which is there once the form has been laid out.
      try? await Task.sleep(for: .milliseconds(300))
      if !Task.isCancelled { showPrintPanel() }
    }
  }

  private var file: some View {
    Section {
      VStack(alignment: .leading, spacing: Spacing.space3) {
        Label {
          VStack(alignment: .leading, spacing: Spacing.space05) {
            Text(verbatim: outcome.file.name).shadowFont(.headline).foregroundStyle(ShadowColor.textPrimary)
            Text(verbatim: Int64(outcome.file.bytes).formatted(.byteCount(style: .file))).shadowFont(.footnote).foregroundStyle(ShadowColor.textSecondary)
          }
        } icon: {
          Image(systemName: outcome.kind.symbol).foregroundStyle(.tint)
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier(TransferAccessibilityID.exportReady(outcome.kind.rawValue))
        FinishedFileActions(
          file: outcome.file,
          identifiers: .init(save: TransferAccessibilityID.exportSave, share: TransferAccessibilityID.exportShare, failure: TransferAccessibilityID.exportSaveFailed))
        if canPrint || ExportKind.hasPreview(outcome.file) {
          ViewThatFits(in: .horizontal) {
            HStack(spacing: Spacing.space3) { looks }
            VStack(alignment: .leading, spacing: Spacing.space2) { looks }
          }
          // Around both layouts, since the one that is not shown has no window.
          .background(PrintAnchorView(anchor: anchor))
        }
        if printFailed {
          ShadowValidationMessage(
            Text("It could not be printed. Save the PDF and print it from another app.", tableName: "Transfer"), identifier: TransferAccessibilityID.exportPrintFailed)
        }
        if PDFPrinter.keepsPanelClosed, printsAsked > 0 { Text(verbatim: "\(printsAsked)").accessibilityIdentifier(TransferAccessibilityID.exportPrintPanel) }
      }
      if let sheets = outcome.sheets {
        LabeledContent {
          Text(sheets, format: .number)
        } label: {
          Text("Printed pages", tableName: "Transfer")
        }
      }
      CountRow(outcome.counts.pages, Text("Pages", tableName: "Transfer"))
      CountRow(outcome.counts.databases, Text("Databases", tableName: "Transfer"))
      CountRow(outcome.counts.rows, Text("Rows", tableName: "Transfer"))
      CountRow(outcome.counts.attachments, Text("Attachments", tableName: "Transfer"))
    } header: {
      Text("Your file is ready", tableName: "Transfer")
    }
  }

  private var canPrint: Bool { outcome.kind == .pdf && PDFPrinter.isAvailable }

  @ViewBuilder
  private var looks: some View {
    if canPrint {
      Button {
        showPrintPanel()
      } label: {
        Label(title: { Text("Print…", tableName: "Transfer") }, icon: { Image(systemName: "printer") })
      }
      .buttonStyle(.shadowBordered)
      .accessibilityIdentifier(TransferAccessibilityID.exportPrint)
    }
    if ExportKind.hasPreview(outcome.file) {
      Button {
        preview = outcome.file.url
      } label: {
        Label(title: { Text("Preview", tableName: "Transfer") }, icon: { Image(systemName: "eye") })
      }
      .buttonStyle(.shadowBordered)
      .accessibilityIdentifier(TransferAccessibilityID.exportPreview)
    }
  }

  private func showPrintPanel() {
    guard canPrint else { return }
    printFailed = false
    if PDFPrinter.show(outcome.file.url, title: outcome.file.name, isLandscape: isLandscape, from: anchor, failed: { printFailed = true }) {
      printsAsked += 1
    } else {
      printFailed = true
    }
  }

  @ViewBuilder
  private var missing: some View {
    if !outcome.missing.isEmpty {
      Section {
        LeftOutNames(
          Text("\(outcome.missing.count) attachments are missing from this file", tableName: "Transfer"), names: outcome.missing, identifier: TransferAccessibilityID.exportMissing)
      } footer: {
        ShadowSectionFooter(Text("They are on none of your devices, or could not be downloaded. Check your connection, then export again.", tableName: "Transfer"))
      }
    }
    if outcome.lacksNewerChanges {
      Section {
        ShadowCallout(
          Text("Some newer changes are not in it", tableName: "Transfer"),
          message: Text("Your workspace holds changes from a newer version of Shadow Folio, which this one can’t read. Update the app for a full backup.", tableName: "Transfer"),
          intent: .warning, identifier: TransferAccessibilityID.exportNewer)
      }
    }
  }

  @ViewBuilder
  private var warnings: some View {
    let lost = outcome.warnings.filter { !$0.isKeptForImport }
    let kept = outcome.warnings.filter(\.isKeptForImport)
    if !lost.isEmpty {
      Section {
        ForEach(lost) { ExportWarningRow(warning: $0, kind: outcome.kind) }
      } header: {
        Text("Different in this file", tableName: "Transfer")
      }
    }
    if !kept.isEmpty {
      Section {
        DisclosureGroup {
          ForEach(kept) { ExportWarningRow(warning: $0, kind: outcome.kind, isQuiet: true) }
        } label: {
          Text("What other apps don’t show", tableName: "Transfer").shadowFont(.subheadline).foregroundStyle(ShadowColor.textSecondary)
        }
        .accessibilityIdentifier(TransferAccessibilityID.exportKept)
      } footer: {
        ShadowSectionFooter(Text("Shadow Folio brings all of it back when you import this file.", tableName: "Transfer"))
      }
    }
  }
}

private struct ExportWarningRow: View {
  let warning: ExportWarning
  let kind: ExportKind
  var isQuiet = false

  var body: some View {
    VStack(alignment: .leading, spacing: Spacing.space05) {
      Text(ExportWarningWords.text(warning.code, in: kind))
        .shadowFont(isQuiet ? .footnote : .subheadline)
        .foregroundStyle(isQuiet ? ShadowColor.textSecondary : ShadowColor.textPrimary)
      if let places = ExportWarningWords.places(warning) {
        Text(verbatim: places).shadowFont(.caption).foregroundStyle(ShadowColor.textSecondary).lineLimit(2)
      }
    }
    .accessibilityElement(children: .combine)
  }
}
