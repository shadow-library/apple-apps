import Foundation

/// Goes over the blocks of a page once everything is known: links find the headings they lead to, tables of databases give way to views, and what leads nowhere keeps
/// only its words.
struct BlockFinisher {
  private struct Shown {
    let page: PageID
    let title: String
    let rows: Int
    let columns: [String]
    let views: [(id: ViewID, columns: [String])]
  }

  private let views: [[BlockID: Int]]
  private let pages: [(isRecorded: Bool, isUnchanged: Bool, kept: Set<BlockID>)]
  private let ids: [PageID]
  private let titles: [PageID: String]
  private let known: Set<PageID>
  private let databases: [PageID: Shown]
  private let headings: [BlockID: BlockID?]
  private let blocks: Set<BlockID>
  private let moment: EditMoment
  private var seen = Set<BlockID>()
  /// How many links of each page lead nowhere.
  private(set) var lost: [Int: Int] = [:]
  private var node = 0

  init(_ content: SetImport, shown: [Bool]) {
    let nodes = content.nodes
    ids = nodes.map(\.id)
    views = nodes.map(\.content.views)
    pages = nodes.map { ($0.item != nil, $0.content.isUnchanged, $0.content.kept) }
    moment = content.moment
    let live = nodes.indices.filter { shown[$0] }
    titles = Dictionary(uniqueKeysWithValues: nodes.indices.map { (nodes[$0].id, content.title(of: $0)) })
    known = Set(live.map { nodes[$0].id }).union(content.outside.pages)
    var databases = [PageID: Shown]()
    for node in live {
      guard let database = nodes[node].database else { continue }
      databases[nodes[node].id] = Shown(
        page: nodes[node].id, title: content.title(of: node), rows: nodes[node].table?.rows.count ?? 0, columns: database.properties.map { OptionList.key($0.name) },
        views: database.views.map { view in
          (view.id, view.fields(of: database.properties).filter { $0.isVisible && $0.key != .title }.map { OptionList.key($0.name) })
        })
    }
    self.databases = databases
    let places = content.anchors.places
    var names = [Int: HeadingNames]()
    for node in Set(places.values.map(\.node)) where shown[node] { names[node] = HeadingNames(title: content.title(of: node), nodes[node].content.branches) }
    var blocks = Set<BlockID>()
    for node in live where content.recorded != nil || !nodes[node].content.anchors.isEmpty { Self.collect(nodes[node].content.branches, &blocks) }
    headings = places.mapValues { [blocks] place in
      guard shown[place.node] else { return nil }
      let page = nodes[place.node].content
      if let before = page.headings?[place.name], page.kept.contains(before) { return before }
      if let named = page.anchors[place.name], blocks.contains(named) { return named }
      return names[place.node]?[place.name]
    }
    self.blocks = blocks
  }

  private static func collect(_ branches: [BlockBranch], _ ids: inout Set<BlockID>) {
    for branch in branches {
      ids.insert(branch.block.id)
      collect(branch.children, &ids)
    }
  }

  mutating func finished(_ branches: [BlockBranch], of node: Int) -> [BlockBranch] {
    self.node = node
    return finished(branches)
  }

  mutating func finished(_ value: CellValue) -> CellValue {
    guard case .text(let text) = value else { return value }
    return .text(finished(text))
  }

  private mutating func finished(_ branches: [BlockBranch]) -> [BlockBranch] {
    var result = [BlockBranch]()
    var index = 0
    while index < branches.count {
      let branch = branches[index]
      index += 1
      if let database = views[node][branch.block.id] {
        if database != node { result.append(view(of: ids[database], id: branch.block.id)) }
        continue
      }
      if branch.children.isEmpty, let database = database(shownBy: branch.block) {
        let table = index < branches.count ? view(of: database, in: branches[index]) : nil
        // The app's own export never writes a view without its table.
        if table == nil, pages[node].isRecorded {
          result.append(BlockBranch(finished(branch.block)))
          continue
        }
        if table != nil {
          index += 1
          if index < branches.count, Self.tells(branches[index], rows: branches[index - 1].children.count - 1, of: database.rows) { index += 1 }
        }
        result.append(view(of: database.page, id: branch.block.id, table ?? nil))
        continue
      }
      result.append(BlockBranch(finished(branch.block), finished(branch.children)))
    }
    return result
  }

  private mutating func finished(_ block: Block) -> Block {
    var block = block
    if !seen.insert(block.id).inserted { block = block.copy(id: moment.newID()) }
    if !block.text.isEmpty { block.text = finished(block.text) }
    guard !block.attributes.isEmpty else { return block }
    if !block.attributes.caption.isEmpty { block.attributes.caption = finished(block.attributes.caption) }
    if block.type == .tableRow {
      var cells = block.attributes.cells
      for (column, text) in cells { cells[column] = finished(text) }
      block.attributes.cells = cells
    }
    if block.type == .pageLink || block.type == .databaseView, let page = block.attributes.page, !known.contains(page) {
      lost[node, default: 0] += 1
      return Block(id: block.id, .paragraph, RichText(titles[page] ?? ""))
    }
    return block
  }

  private mutating func finished(_ text: RichText) -> RichText {
    guard text.spans.contains(where: { $0.style.target?.page != nil }) else { return text }
    var missing = 0
    let result = text.mappingTargets { target in
      guard let page = target.page else { return target }
      guard known.contains(page) else {
        missing += 1
        return nil
      }
      guard case .block(_, let block) = target else { return target }
      if let heading = headings[block] { return heading.map { .block(page, $0) } ?? .page(page) }
      // A page from elsewhere in the workspace keeps its blocks to itself.
      return blocks.contains(block) || titles[page] == nil ? target : .page(page)
    }
    if missing > 0 { lost[node, default: 0] += missing }
    return result
  }

  // Databases.

  private func view(of database: PageID, id: BlockID, _ view: ViewID? = nil) -> BlockBranch {
    BlockBranch(PageLinks.block(showing: database, variant: .known(.database), view: view ?? databases[database]?.views.first?.id, id: id))
  }

  /// The database a link on a line of its own leads to.
  private func database(shownBy block: Block) -> Shown? {
    if pages[node].isUnchanged || pages[node].kept.contains(block.id) { return nil }
    switch block.type.known {
    case .pageLink: return block.attributes.page.flatMap { databases[$0] }
    case .paragraph:
      guard block.text.spans.count == 1, case .page(let page) = block.text.spans[0].style.target else { return nil }
      return databases[page]
    default: return nil
    }
  }

  /// An export writes a view as the way to the database and the rows it showed. Nil when the block is no such table; the inner value is the view that has its columns.
  private func view(of database: Shown, in branch: BlockBranch) -> ViewID?? {
    guard branch.block.type == .table, branch.block.attributes.hasHeaderRow, let head = branch.children.first?.block else { return nil }
    let cells = head.attributes.cells
    let names = branch.block.attributes.tableColumns.dropFirst().map { OptionList.key(cells[$0.id]?.plain ?? "") }
    let own = names.filter(database.columns.contains)
    // The tags and times every row has are columns too, in words of the owner's language.
    guard names.count - own.count <= 3, !own.isEmpty || database.columns.isEmpty else { return nil }
    return .some(database.views.first { Array($0.columns.prefix(names.count)) == names && $0.columns.count == names.count }?.id)
  }

  /// Whether a line after a table only says how many of the rows it shows.
  private static func tells(_ branch: BlockBranch, rows: Int, of total: Int) -> Bool {
    guard branch.block.type == .paragraph, branch.children.isEmpty, rows < total else { return false }
    let digits = branch.block.text.plain.filter(\.isNumber)
    return digits == "\(rows)\(total)" || digits == "\(total)\(rows)"
  }
}
