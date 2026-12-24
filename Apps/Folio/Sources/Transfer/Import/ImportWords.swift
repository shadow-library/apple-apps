import FolioCore
import Foundation
import SwiftUI

nonisolated enum ImportWords {
  /// Names for what the files have no name for.
  static var made: ImportOptions.Words {
    ImportOptions.Words(
      files: String(localized: "Files", table: "Import"), pictures: String(localized: "Pictures", table: "Import"), picture: String(localized: "Picture", table: "Import"),
      database: String(localized: "Database", table: "Import"), view: String(localized: "Table", table: "Import"), column: String(localized: "Column", table: "Import"),
      asText: String(localized: "as text", table: "Import"))
  }

  /// What there is of each kind, in the order people think of it.
  static func parts(of totals: ImportTotals) -> [String] {
    var parts = [String]()
    if totals.pages > 0 { parts.append(String(localized: "\(totals.pages) pages", table: "Import")) }
    if totals.folders > 0 { parts.append(String(localized: "\(totals.folders) folders", table: "Import")) }
    if totals.databases > 0 { parts.append(String(localized: "\(totals.databases) databases", table: "Import")) }
    if totals.rows > 0 { parts.append(rows(totals.rows)) }
    if totals.templates > 0 { parts.append(String(localized: "\(totals.templates) templates", table: "Import")) }
    if totals.attachments > 0 {
      let size = Int64(totals.attachmentBytes).formatted(.byteCount(style: .file))
      parts.append(String(localized: "\(totals.attachments) attachments (\(size))", table: "Import"))
    }
    return parts
  }

  static func summary(of totals: ImportTotals) -> String { parts(of: totals).formatted(.list(type: .and)) }

  static func rows(_ count: Int) -> String { String(localized: "\(count) rows", table: "Import") }

  static func origin(_ draft: ImportDraft) -> String {
    let isMixed = draft.plan != nil && !draft.sources.packages.isEmpty
    guard !isMixed, let plan = draft.plan else {
      return isMixed ? String(localized: "From several places", table: "Import") : String(localized: "Pages saved by Shadow Folio", table: "Import")
    }
    return switch plan.origin {
    case .notion: String(localized: "A Notion export", table: "Import")
    case .folio: String(localized: "A Shadow Folio export", table: "Import")
    case .files: String(localized: "Files from other apps", table: "Import")
    }
  }

  static func step(_ step: ImportStep) -> TransferStep {
    let title =
      switch step.stage {
      case .opening: LocalizedStringResource("Opening the files", table: "Import")
      case .checking: LocalizedStringResource("Checking that the file is whole", table: "Import")
      case .reading: LocalizedStringResource("Reading pages and tables", table: "Import")
      case .safeguarding: LocalizedStringResource("Making a backup of your workspace first", table: "Import")
      case .attachments: LocalizedStringResource("Adding attachments", table: "Import")
      case .pages: LocalizedStringResource("Adding pages", table: "Import")
      }
    return TransferStep(title: title, fraction: step.fraction)
  }

  static func heading(of weight: ImportFinding.Weight) -> Text {
    switch weight {
    case .lost: Text("Left out", tableName: "Import")
    case .changed: Text("Comes in changed", tableName: "Import")
    case .passedOver: Text("Not needed", tableName: "Import")
    }
  }

  static func symbol(of weight: ImportFinding.Weight) -> String {
    switch weight {
    case .lost: "minus.circle"
    case .changed: "arrow.triangle.2.circlepath"
    case .passedOver: "eye.slash"
    }
  }

  static func line(of place: ImportFinding.Place) -> String {
    let words = [place.file, place.detail].filter { !$0.isEmpty }.joined(separator: " \u{B7} ")
    return place.count > 1 ? "\(words) (\(times(place.count)))" : words
  }

  static func times(_ count: Int) -> String { String(localized: "\(count) times", table: "Import") }

  /// Everything that was left out or changed, for a text the owner can keep.
  static func list(_ findings: [ImportFinding], missing: [MissingAttachment] = []) -> String {
    var parts = findings.map { finding in ([title(of: finding), explanation(of: finding.kind)] + finding.places.map { "- \(line(of: $0))" }).joined(separator: "\n") }
    if !missing.isEmpty { parts.append(([self.missing(missing.count)] + missing.map { "- \(name(of: $0))" }).joined(separator: "\n")) }
    return parts.joined(separator: "\n\n")
  }

  static func missing(_ count: Int) -> String { String(localized: "\(count) attachments could not be read", table: "Import") }

  static func name(of file: MissingAttachment) -> String { file.name.isEmpty ? String(localized: "Picture", table: "Import") : file.name }
}

nonisolated extension ImportWords {
  static func title(of finding: ImportFinding) -> String {
    let count = finding.count
    let columns = finding.places.count
    switch finding.kind {
    case .backupAside: return String(localized: "\(count) backups were set aside", table: "Import")
    case .pagesUnreadable: return String(localized: "\(count) Shadow Folio files can’t be read", table: "Import")
    case .attachmentAbsent: return String(localized: "\(count) attachments have no file", table: "Import")
    case .warning(let kind):
      switch kind {
      case .skippedFile: return String(localized: "\(count) files have nothing to add", table: "Import")
      case .hiddenFile: return String(localized: "\(count) hidden files", table: "Import")
      case .unsafePath: return String(localized: "\(count) files lead somewhere else", table: "Import")
      case .tooDeep: return String(localized: "\(count) files are in too many folders", table: "Import")
      case .unreadableFile: return String(localized: "\(count) files can’t be read", table: "Import")
      case .fileTooLarge: return String(localized: "\(count) files are too large", table: "Import")
      case .attachmentTooLarge: return String(localized: "\(count) attachments are too large", table: "Import")
      case .missingPage: return String(localized: "\(count) pages have no file", table: "Import")
      case .movedUp: return String(localized: "\(count) pages moved up", table: "Import")
      case .attachmentMissing: return String(localized: "\(count) pictures or files are missing", table: "Import")
      case .linkTargetMissing: return String(localized: "\(count) links lead nowhere", table: "Import")
      case .remotePicture: return String(localized: "\(count) pictures are on the web", table: "Import")
      case .unsupportedBlock: return String(localized: "\(count) parts of pages have no match", table: "Import")
      case .equationAsCode: return String(localized: "\(count) equations are kept as code", table: "Import")
      case .tagLeftOut: return String(localized: "\(count) tags have names that are too long", table: "Import")
      case .valuesAsText: return String(localized: "\(count) values didn’t fit their column", table: "Import")
      case .computedValues: return String(localized: "\(columns) columns no longer work out their values", table: "Import")
      case .changesIgnored: return String(localized: "\(count) changed values", table: "Import")
      case .detailsLost: return String(localized: "\(count) details of changed pages", table: "Import")
      case .relationAsText: return String(localized: "\(columns) relations are kept as text", table: "Import")
      case .unclearDates: return String(localized: "\(columns) columns have dates that can be read in two ways", table: "Import")
      case .unclearRows: return String(localized: "\(count) rows look the same", table: "Import")
      case .viewsNotIncluded: return String(localized: "\(columns) databases come without their views", table: "Import")
      case .recordUnreadable: return String(localized: "\(count) exports lost their details", table: "Import")
      }
    }
  }

  static func explanation(of kind: ImportFinding.Kind) -> String {
    switch kind {
    case .backupAside: String(localized: "A backup holds a whole workspace. Open it by itself to restore it.", table: "Import")
    case .pagesUnreadable: String(localized: "They are damaged, or a newer version of Shadow Folio made them.", table: "Import")
    case .attachmentAbsent: String(localized: "The files were not there when the pages were saved. Their places in the pages stay.", table: "Import")
    case .warning(let kind):
      switch kind {
      case .skippedFile: String(localized: "They belong to the export itself, such as stylesheets and lists of contents.", table: "Import")
      case .hiddenFile: String(localized: "Other apps keep their settings in them.", table: "Import")
      case .unsafePath: String(localized: "They lead out of the folder or archive you chose, so they are not opened.", table: "Import")
      case .tooDeep: String(localized: "Folders can be up to \(ImportLimits.depth) deep.", table: "Import")
      case .unreadableFile: String(localized: "They are damaged, protected or of a kind Shadow Folio doesn’t read.", table: "Import")
      case .fileTooLarge: String(localized: "They hold more than one page or database can. Split or unpack them and import them again.", table: "Import")
      case .attachmentTooLarge: String(localized: "Attachments can be up to 64 MB.", table: "Import")
      case .missingPage: String(localized: "The export lists them, but their files are not in it.", table: "Import")
      case .movedUp: String(localized: "They were inside so many others that they are now beside the page they were in.", table: "Import")
      case .attachmentMissing: String(localized: "Pages show them, but they are not among the files you chose.", table: "Import")
      case .linkTargetMissing: String(localized: "The pages they lead to are not among the files. The words of the links stay.", table: "Import")
      case .remotePicture: String(localized: "They become links, since an import loads nothing from the web.", table: "Import")
      case .unsupportedBlock: String(localized: "Pages in Shadow Folio have nothing like them.", table: "Import")
      case .equationAsCode: String(localized: "Their notation stays as it was written.", table: "Import")
      case .tagLeftOut: String(localized: "Their pages come in without them.", table: "Import")
      case .valuesAsText: String(localized: "They are in a text column beside it.", table: "Import")
      case .computedValues: String(localized: "They were formulas or rollups and keep the results they had.", table: "Import")
      case .changesIgnored: String(localized: "They were changed outside Shadow Folio, in places that only show what stands elsewhere.", table: "Import")
      case .detailsLost:
        String(localized: "The words are all there, but some colors, dates or reusable blocks had no place left in the changed text.", table: "Import")
      case .relationAsText: String(localized: "The pages they lead to are not all rows of one imported database.", table: "Import")
      case .unclearDates: String(localized: "They stay text unless you choose how to read them.", table: "Import")
      case .unclearRows: String(localized: "Their names and values are the same, so the pages in them may be exchanged.", table: "Import")
      case .viewsNotIncluded: String(localized: "The export doesn’t say how they were sorted, filtered and laid out.", table: "Import")
      case .recordUnreadable: String(localized: "Formulas, relations and views are missing. The pages and their values are there.", table: "Import")
      }
    }
  }
}
