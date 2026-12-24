import FolioCore
import Foundation
import ShadowCore

/// A template as the page it would make now, ready to be drawn. Nothing is written for it.
nonisolated struct RenderedTemplate: Equatable, Sendable {
  let title: String
  let icon: PageIcon?
  let cover: PageCover?
  let summary: String
  let blocks: BlockTree
  /// For a database template, its columns and first rows.
  let table: DatabaseSample?
  /// Pages that come along inside it.
  let pages: [PageSummary]

  @concurrent
  static func make(_ content: TemplateContent, answers: FormAnswers, in context: TemplateContext) async -> RenderedTemplate? {
    RenderedTemplate(content, answers: answers, in: context)
  }

  /// Blocks keep the template's own ids, so that a preview that is made again with other answers stays where it is and only changes what differs.
  init?(_ content: TemplateContent, answers: FormAnswers, in context: TemplateContext) {
    let bundle = TemplateEngine.instantiate(content, answers: answers, in: context) { $0 }
    guard let page = bundle.roots.first.flatMap({ bundle.pages[$0] }) else { return nil }
    title = page.page.title
    icon = page.page.icon
    cover = page.page.cover
    summary = page.page.summary
    blocks = Self.showingDatabases(in: page.blocks, of: bundle)
    table = page.database.map { DatabaseSample($0, rows: bundle.rows(of: page.page.id)) }
    pages = bundle.pages(in: .page(page.page.id)).map { PageSummary($0.page) }
  }

  /// A database that comes with the page is nowhere in the workspace yet, so the block that shows it stands as a plain table of its columns and rows.
  private static func showingDatabases(in tree: BlockTree, of bundle: ContentBundle) -> BlockTree {
    var tree = tree
    for id in tree.ordered {
      guard let block = tree[id], block.type == .databaseView, let position = tree.position(of: id) else { continue }
      guard let page = block.attributes.page.flatMap({ bundle.pages[$0] }), let database = page.database else { continue }
      let sample = DatabaseSample(database, rows: bundle.rows(of: page.page.id))
      tree.remove(id)
      tree.insert([title(page.page, of: id), sample.table(of: id)], at: position)
    }
    return tree
  }

  private static func title(_ page: PageRecord, of block: BlockID) -> BlockBranch {
    BlockBranch(Block(id: DatabaseSample.id(block, "title"), .heading3, RichText(TemplateWords.pageTitle(page.title))))
  }
}

/// A few columns and rows of a database that is not in the workspace, as words.
nonisolated struct DatabaseSample: Equatable, Sendable {
  static let columnLimit = 5
  static let rowLimit = 4

  /// The title's column is first and has no name here.
  let columns: [String]
  let rows: [[String]]
  let hiddenColumns: Int

  init(_ database: DatabaseContent, rows: [PageContent]) {
    let shown = database.properties.prefix(Self.columnLimit - 1)
    let options = Dictionary(database.options.map { ($0.id, $0.name) }) { first, _ in first }
    columns = shown.map(\.name)
    hiddenColumns = database.properties.count - shown.count
    self.rows = rows.prefix(Self.rowLimit).map { row in [row.page.title] + shown.map { Self.words(row.cells[$0.id], options) } }
  }

  /// The sample as a table block, with ids that stay the same each time it is made.
  func table(of block: BlockID) -> BlockBranch {
    let names = [String(localized: "Name", table: "Templates")] + columns
    let ids = names.indices.map { "c\($0)" }
    var attributes = BlockAttributes()
    attributes.tableColumns = ids.map { TableColumn(id: $0) }
    attributes.hasHeaderRow = true
    let rows = ([names] + rows).enumerated().map { index, words in
      var row = BlockAttributes()
      row.cells = Dictionary(zip(ids, words.map { RichText($0) })) { first, _ in first }
      return BlockBranch(Block(id: Self.id(block, "row\(index)"), .tableRow, attributes: row))
    }
    return BlockBranch(Block(id: Self.id(block, "table"), .table, attributes: attributes), rows)
  }

  static func id(_ block: BlockID, _ part: String) -> BlockID { BlockID(derivedID("com.shadow.apps.folio.template-preview", "\(block)|\(part)")) }

  private static func words(_ value: CellValue?, _ options: [OptionID: String]) -> String {
    switch value {
    case .text(let text): text.plain
    case .number(let number): number.formatted(.number)
    case .option(let id): options[id] ?? ""
    case .options(let ids): ids.compactMap { options[$0] }.joined(separator: ", ")
    case .date(let date): DateText.string(date)
    case .checkbox(let isOn): isOn ? String(localized: "Yes", table: "Templates") : String(localized: "No", table: "Templates")
    case .url(let text), .email(let text), .phone(let text): text
    case .files(let files): files.map(\.name).joined(separator: ", ")
    case .relation, .unknown, nil: ""
    }
  }
}
