import FolioCore
import Foundation

/// What a file could not hold, one sentence for each. They say how the file is, so that they are as true of what an import brings back.
nonisolated enum ExportWarningWords {
  static func text(_ code: ExportWarning.Code, in kind: ExportKind) -> LocalizedStringResource {
    switch code {
    case .colors: LocalizedStringResource("Colors of text and blocks don’t show.", table: "Transfer")
    case .cellStyles: LocalizedStringResource("Values in databases are plain text, without bold, links and other styles.", table: "Transfer")
    case .dates: LocalizedStringResource("Dates in a text are plain words.", table: "Transfer")
    case .icons:
      kind == .markdown
        ? LocalizedStringResource("Icons that aren’t emoji don’t show.", table: "Transfer") : LocalizedStringResource("Icons that are symbols don’t show.", table: "Transfer")
    case .pageDetails: LocalizedStringResource("Some looks of a page, such as its font, its width or its cover, don’t show.", table: "Transfer")
    case .pictureSizes: LocalizedStringResource("Pictures have their own size, not the one you gave them.", table: "Transfer")
    case .tableLooks: LocalizedStringResource("Columns of tables don’t have the width you gave them.", table: "Transfer")
    case .captions: LocalizedStringResource("Captions of code, tables and web links are ordinary paragraphs.", table: "Transfer")
    case .syncedBlocks: LocalizedStringResource("Reusable blocks are copies of what they show. Changing one no longer changes the others.", table: "Transfer")
    case .emptySyncedBlocks: LocalizedStringResource("Some reusable blocks are left out, because there is nothing for them to show.", table: "Transfer")
    case .databaseViews: LocalizedStringResource("Databases inside a page are plain tables, without groups, a board or a calendar.", table: "Transfer")
    case .shortenedTables: shortened(in: kind)
    case .savedViews: LocalizedStringResource("Each database is one table, without its views.", table: "Transfer")
    case .conditionalBlocks: LocalizedStringResource("Blocks that a template shows only for some answers are all there.", table: "Transfer")
    case .newerContent:
      LocalizedStringResource("Some of this was made with a newer version of Shadow Folio and may be incomplete. Update the app, then export again.", table: "Transfer")
    case .linksOutside: LocalizedStringResource("Links to pages that are not in this file are plain words.", table: "Transfer")
    case .blockLinks: LocalizedStringResource("Links to a block lead to the top of its page.", table: "Transfer")
    case .valueErrors: LocalizedStringResource("Formulas and rollups that show an error are empty.", table: "Transfer")
    case .rowsAlone: LocalizedStringResource("The values of a row are plain text, because its database is not in this file.", table: "Transfer")
    case .deepFolders: LocalizedStringResource("Pages many levels down are in a folder further up, because file paths can’t be that long.", table: "Transfer")
    case .textLeftOut: LocalizedStringResource("The text of pages is left out. Only databases are in this file.", table: "Transfer")
    case .attachmentsLeftOut:
      kind == .pdf
        ? LocalizedStringResource("Pictures are left out. Their names are there instead.", table: "Transfer")
        : LocalizedStringResource("Attachments are left out. Their names are there instead.", table: "Transfer")
    case .templatesLeftOut: LocalizedStringResource("Templates are left out. A full backup has them.", table: "Transfer")
    case .trashLeftOut: LocalizedStringResource("Pages in the trash are left out.", table: "Transfer")
    case .recordsLeftOut:
      LocalizedStringResource("There is too much here for Shadow Folio to bring everything back exactly as it was. Export it in parts, or make a full backup.", table: "Transfer")
    }
  }

  private static func shortened(in kind: ExportKind) -> LocalizedStringResource {
    kind == .pdf
      ? LocalizedStringResource("Long tables end early and say how many rows there are. You can export them again with every row.", table: "Transfer")
      : LocalizedStringResource("Long tables inside a page end early and say how many rows there are. The file of the database has them all.", table: "Transfer")
  }

  /// The pages something is about, or nil when it is about the whole file.
  static func places(_ warning: ExportWarning) -> String? {
    guard !warning.pages.isEmpty else { return nil }
    let shown = warning.pages.prefix(3).map { "“\(PageWords.title($0))”" }
    if warning.pages.count > shown.count {
      let few = shown.joined(separator: ", ")
      return String(localized: "In \(few) and others", table: "Transfer")
    }
    let all = shown.formatted(.list(type: .and))
    return String(localized: "In \(all)", table: "Transfer")
  }
}
