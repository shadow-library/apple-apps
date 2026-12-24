import FolioCore
import Foundation

/// What can be made of pages. The raw values are remembered as the owner’s last choice.
nonisolated enum ExportKind: String, CaseIterable, Identifiable, Sendable {
  case pdf, markdown, html, csv, pages, backup

  var id: Self { self }

  /// The core’s own, for those it writes as files other programs read.
  var format: ExportFormat? {
    switch self {
    case .markdown: .markdown
    case .html: .html
    case .csv: .csv
    case .pdf, .pages, .backup: nil
    }
  }

  var title: LocalizedStringResource {
    switch self {
    case .pdf: LocalizedStringResource("PDF", table: "Transfer")
    case .markdown: LocalizedStringResource("Markdown", table: "Transfer")
    case .html: LocalizedStringResource("Website (HTML)", table: "Transfer")
    case .csv: LocalizedStringResource("Tables (CSV)", table: "Transfer")
    case .pages: LocalizedStringResource("Shadow Folio Pages", table: "Transfer")
    case .backup: LocalizedStringResource("Full Backup", table: "Transfer")
    }
  }

  /// What it keeps and what it loses.
  var summary: LocalizedStringResource {
    switch self {
    case .pdf:
      LocalizedStringResource("Pages to read and print, with working links. Pictures are in it; other attachments are only named.", table: "Transfer")
    case .markdown:
      LocalizedStringResource(
        "Text files for other note apps, with a CSV file for each database. Colors, covers and views don’t show there, but Shadow Folio can bring them back.", table: "Transfer")
    case .html:
      LocalizedStringResource(
        "A website that opens in any browser, also offline. It keeps the look of your pages. Each database becomes one table without its views.", table: "Transfer")
    case .csv:
      LocalizedStringResource("Every row and property of your databases, for spreadsheets. The text of pages, colors and attachments are left out.", table: "Transfer")
    case .pages:
      LocalizedStringResource(
        "One file to move pages to another Shadow Folio workspace, with everything inside them. Earlier versions are left out, and other apps can’t open it.",
        table: "Transfer")
    case .backup:
      LocalizedStringResource(
        "Everything in your workspace, with earlier versions, templates and the trash. Shadow Folio can restore it; other apps can’t open it.", table: "Transfer")
    }
  }

  var symbol: String {
    switch self {
    case .pdf: "doc.richtext"
    case .markdown: "text.document"
    case .html: "globe"
    case .csv: "tablecells"
    case .pages: "doc.on.doc"
    case .backup: "externaldrive"
    }
  }

  /// Whether the system can show the file by itself.
  static func hasPreview(_ file: FinishedFile) -> Bool {
    switch file.kind {
    case .pdf, .markdown, .html, .csv: true
    case .zip, .pages, .backup: false
    }
  }
}
