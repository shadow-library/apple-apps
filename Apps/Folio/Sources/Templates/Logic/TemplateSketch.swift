import FolioCore

/// What the small picture of a template is drawn from: the first lines of its page, or the columns and rows of its database.
nonisolated struct TemplateSketch: Equatable, Sendable {
  enum Mark: Equatable {
    case none
    case heading(Int)
    case bullet
    case number(Int)
    case box(Bool)
    case toggle
    case quote
    case callout(FolioColor?)
    case code
    case link
  }

  enum Line: Equatable {
    case text(Mark, String, indent: Int)
    case divider
    case picture
    case table(columns: Int, rows: Int)
    case columns([String])
  }

  static let lineLimit = 12
  static let columnLimit = 4

  var title = ""
  var icon: PageIcon?
  var cover: PageCover?
  var lines: [Line] = []
  /// Titles of the database's columns, the title's own left out.
  var columns: [String] = []
  /// Titles of the database's first rows.
  var rows: [String] = []
  var isDatabase = false

  init(_ page: PageRecord, blocks: BlockTree, database: DatabaseContent? = nil, rows: [PageRecord] = []) {
    title = VariableText.readable(page.title)
    icon = page.icon
    cover = page.cover
    guard let database else {
      lines = Self.lines(of: blocks)
      return
    }
    isDatabase = true
    columns = database.properties.prefix(Self.columnLimit - 1).map(\.name)
    self.rows = rows.prefix(Self.lineLimit / 2).map { VariableText.readable($0.title) }
  }

  static func load(_ root: PageID, in reads: IndexReads) throws(FolioError) -> TemplateSketch? {
    guard let page = try reads.page(root) else { return nil }
    guard page.variant.known == .database else { return TemplateSketch(page, blocks: try reads.blocks(of: root)) }
    return TemplateSketch(page, blocks: BlockTree(root), database: try reads.databaseContent(of: root), rows: try reads.pages(in: .database(root)))
  }

  init?(_ content: TemplateContent) {
    guard let page = content.bundle.pages[content.template.root] else { return nil }
    self.init(page.page, blocks: page.blocks, database: page.database, rows: content.bundle.rows(of: page.page.id).map(\.page))
  }

  private static func lines(of tree: BlockTree) -> [Line] {
    var lines = [Line]()
    var stack = tree.roots.reversed().map { (id: $0, indent: 0) }
    var numbers = [BlockID?: Int]()
    while let (id, indent) = stack.popLast(), lines.count < lineLimit {
      guard let block = tree[id], let type = block.type.known else { continue }
      let parent = tree.parent(of: id)
      numbers[parent] = type == .numbered ? (numbers[parent] ?? 0) + 1 : nil
      var inside = tree.children(of: id)
      switch type {
      case .divider: lines.append(.divider)
      case .image: lines.append(.picture)
      case .table:
        lines.append(.table(columns: max(block.attributes.tableColumns.count, 1), rows: inside.count))
        inside = []
      case .databaseView: lines.append(.table(columns: columnLimit, rows: 3))
      case .columns:
        lines.append(.columns(inside.prefix(3).map { firstWords(of: $0, in: tree) }))
        inside = []
      case .conditional, .column, .tableRow, .contents: break
      case .file, .bookmark, .pageLink, .synced: lines.append(.text(.link, block.attributes.linkTitle ?? "", indent: indent))
      default:
        let words = VariableText.readable(block.text.plain)
        lines.append(.text(mark(of: block, type, number: numbers[parent] ?? 1), words, indent: indent))
      }
      let step = type == .conditional || type == .column ? 0 : 1
      stack += inside.reversed().map { (id: $0, indent: indent + step) }
    }
    return lines
  }

  private static func firstWords(of column: BlockID, in tree: BlockTree) -> String {
    let words = tree.subtree(of: column).lazy.compactMap { tree[$0]?.text.plain }.first { !$0.isEmpty }
    return VariableText.readable(words ?? "")
  }

  private static func mark(of block: Block, _ type: BlockType, number: Int) -> Mark {
    switch type {
    case .heading1, .heading2, .heading3: .heading(type.headingLevel ?? 3)
    case .bulleted: .bullet
    case .numbered: .number(number)
    case .todo: .box(block.isChecked)
    case .toggle: .toggle
    case .quote: .quote
    case .callout: .callout(block.attributes.color)
    case .code: .code
    default: .none
    }
  }
}
