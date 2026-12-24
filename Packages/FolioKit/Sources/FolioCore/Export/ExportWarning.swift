/// Something the format has no place for, told once for all the places it happened in.
public struct ExportWarning: Hashable, Sendable, Identifiable {
  /// The raw values never change: the owner's documentation and the app's words go by them.
  public enum Code: String, CaseIterable, Hashable, Sendable {
    /// The color of a text, and highlights that are not yellow.
    case colors = "folio.export.colors"
    /// Bold, links and other styles within a database's cells.
    case cellStyles = "folio.export.cell_styles"
    /// Dates in a text, which are words now.
    case dates = "folio.export.dates"
    /// Icons that are no emoji.
    case icons = "folio.export.icons"
    /// A page's cover, font and width, and what a folder or a database has beside its title.
    case pageDetails = "folio.export.page_details"
    case pictureSizes = "folio.export.picture_sizes"
    /// The width of a table's columns, and a heading column.
    case tableLooks = "folio.export.table_looks"
    /// Captions of code, tables and web links, which are paragraphs of their own now.
    case captions = "folio.export.captions"
    /// Synced blocks, written as a copy of what they show.
    case syncedBlocks = "folio.export.synced_blocks"
    /// Synced blocks with nothing to show, since their reusable block is gone or would show itself.
    case emptySyncedBlocks = "folio.export.empty_synced_blocks"
    /// Database views in a page, written as plain tables without their layout, groups and sums.
    case databaseViews = "folio.export.database_views"
    /// Tables that leave rows out, which they say below.
    case shortenedTables = "folio.export.shortened_tables"
    /// The saved views of a database.
    case savedViews = "folio.export.saved_views"
    /// Blocks a template shows only for some answers, written as if they always were.
    case conditionalBlocks = "folio.export.conditional_blocks"
    /// What a newer version of the app made, written as far as this one can read it.
    case newerContent = "folio.export.newer_content"
    /// Names of pages that are not in the export, are in the trash or are gone, written without a link.
    case linksOutside = "folio.export.links_outside"
    /// Links to one place in a page, which open the page.
    case blockLinks = "folio.export.block_links"
    /// Cells of a formula or rollup that cannot be worked out, left empty.
    case valueErrors = "folio.export.value_errors"
    /// Rows exported without their database, whose values are only words now.
    case rowsAlone = "folio.export.rows_alone"
    /// Pages nested so deep that they stand in a folder further up.
    case deepFolders = "folio.export.deep_folders"
    /// Pages, and the text of rows, which a table has no place for.
    case textLeftOut = "folio.export.text_left_out"
    case attachmentsLeftOut = "folio.export.attachments_left_out"
    case templatesLeftOut = "folio.export.templates_left_out"
    case trashLeftOut = "folio.export.trash_left_out"
    /// `folio.json` would be too large, so an import of the export brings back only what the other files say.
    case recordsLeftOut = "folio.export.records_left_out"
  }

  /// The most pages a warning names.
  public static let maximumPages = 100

  public let code: Code
  /// How many places it concerns.
  public let count: Int
  /// Where they are, in the order of the export; empty for what belongs to no page of it.
  public let pages: [PageSummary]
  /// Whether an import of the export into Shadow Folio brings it back all the same.
  public let isKeptForImport: Bool

  public var id: Code { code }
}

/// Counts what a format leaves out.
struct ExportReport: Sendable {
  private var counts: [ExportWarning.Code: Int] = [:]
  private var pages: [ExportWarning.Code: [PageID]] = [:]

  mutating func add(_ code: ExportWarning.Code, _ count: Int = 1, on page: PageID? = nil) {
    guard count > 0 else { return }
    counts[code, default: 0] += count
    if let page, pages[code]?.last != page { pages[code, default: []].append(page) }
  }

  func count(_ code: ExportWarning.Code) -> Int { counts[code] ?? 0 }

  /// In the order the codes are listed in.
  func warnings(in content: ExportContent, kept: Set<ExportWarning.Code>) -> [ExportWarning] {
    ExportWarning.Code.allCases.compactMap { code in
      counts[code].map { count in
        var seen = Set<PageID>()
        let named = (pages[code] ?? []).filter { seen.insert($0).inserted }.prefix(ExportWarning.maximumPages)
        return ExportWarning(code: code, count: count, pages: named.compactMap { content.pages[$0].map { PageSummary($0.record) } }, isKeptForImport: kept.contains(code))
      }
    }
  }
}
