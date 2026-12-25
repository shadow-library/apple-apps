import GRDB
import ShadowCore

struct ExportPage: Sendable {
  let record: PageRecord
  var blocks: BlockTree
  var tags = [TagID]()
  /// The pages and rows inside it that are in the export, in order.
  var children = [PageID]()

  var variant: PageVariant { record.variant.known ?? .page }
}

/// Everything an export shows, read in one transaction so that its files agree with one another.
struct ExportContent: Sendable {
  struct ViewKey: Hashable {
    let database: PageID
    let view: ViewID?
  }

  /// Pages whose blocks are read with one query.
  private static let batch = 500

  let roots: [PageID]
  private let outermost: Set<PageID>
  /// Each page before what is inside it.
  let order: [PageID]
  private(set) var pages: [PageID: ExportPage]
  private(set) var tags: [TagID: TagRecord] = [:]
  /// The databases of the export with all their rows.
  private(set) var tables: [PageID: ExportTable] = [:]
  /// The databases that are not in the export while some of their rows are, with those rows.
  private(set) var distantTables: [PageID: ExportTable] = [:]
  private(set) var views: [ViewKey: ExportView] = [:]
  private(set) var synced: [PageID: SyncedContent] = [:]
  /// The values pages still have of databases they were taken out of, for when they come back. Only the app's own record holds them.
  private(set) var spare: [PageID: [PropertyID: CellValue]] = [:]
  /// The titles of pages that are named here, not in the export and not in the trash.
  private(set) var outside: [PageID: String] = [:]
  /// The pages its texts point to, and the blocks they point to in them.
  private(set) var linked = Set<PageID>()
  private(set) var anchors: [PageID: Set<BlockID>] = [:]
  let workspaceName: String
  let trashed: Int
  let templates: Int

  init(_ scope: ExportScope, options: ExportOptions, context: DatabaseContext, in reads: IndexReads, _ progress: ExportProgressHandler = { _ in }) throws {
    let templates = try reads.templates()
    let selection =
      switch scope {
      case .workspace: ExportSelection(PageForest(try reads.all(PageRecord.self), templates: Set(templates.map(\.id))))
      case .pages(let ids, let withSubpages): try ExportSelection(ids, withSubpages: withSubpages, in: reads)
      case .database(let id):
        if let page = try reads.page(id), page.variant != .database { throw FolioError.page(.notADatabase, id) } else { try ExportSelection([id], withSubpages: true, in: reads) }
      }
    guard !selection.order.isEmpty else { throw FolioError.exportEmpty }
    roots = selection.roots
    outermost = Set(selection.roots)
    order = selection.order.map(\.id)
    trashed = selection.trashed
    pages = Dictionary(uniqueKeysWithValues: selection.order.map { ($0.id, ExportPage(record: $0, blocks: BlockTree($0.id), children: selection.children[$0.id] ?? [])) })
    let exported = pages
    self.templates = scope == .workspace ? templates.count : templates.count { template in template.database.map { exported[$0] != nil } ?? false }
    workspaceName = try reads.settings().name

    tags = Dictionary(try reads.tags().map { ($0.id, $0) }) { first, _ in first }
    for start in stride(from: 0, to: order.count, by: Self.batch) {
      try Task.checkCancellation()
      try loadBlocks(of: order[start..<min(start + Self.batch, order.count)], reads)
      progress(ExportProgress(.reading, min(start + Self.batch, order.count), of: order.count))
    }
    try loadTables(context, reads)
    try loadSynced(reads)
    try followLinks(options, context, reads)
  }

  // Loading.

  private mutating func loadBlocks(of ids: ArraySlice<PageID>, _ reads: IndexReads) throws(FolioError) {
    let list = KeyList.text(ids)
    let owned = "WHERE owner IN (SELECT value FROM json_each(?))"
    for (page, records) in Dictionary(grouping: try reads.fetch(BlockRecord.self, owned, [list]), by: \.place.page) {
      var tree = BlockTree(records: records, of: page)
      tree.setVersions([:], [:])
      pages[page]?.blocks = tree
    }
    for (page, found) in Dictionary(grouping: try reads.fetch(PageTagRecord.self, owned, [list]), by: \.page) {
      pages[page]?.tags = found.filter { tags[$0.tag] != nil }.sorted { ($0.addedAt, $0.tag) < ($1.addedAt, $1.tag) }.map(\.tag)
    }
  }

  private mutating func loadTables(_ context: DatabaseContext, _ reads: IndexReads) throws {
    var distant = [PageID: Set<PageID>]()
    for id in order {
      guard let page = pages[id] else { continue }
      if page.variant == .database {
        try Task.checkCancellation()
        tables[id] = try ExportTable(id, .all, context, reads)
      }
      if case .database(let database) = page.record.place.container, pages[database] == nil { distant[database, default: []].insert(id) }
    }
    for (database, rows) in distant where try reads.page(database)?.variant.known == .database {
      distantTables[database] = try ExportTable(database, .some(rows, includingTrashed: true), context, reads)
    }
    let properties = Set(tables.values.flatMap { $0.database.properties.map(\.id) })
    for id in tables.keys { try tables[id]?.keepLinks(without: properties, reads) }
    guard !properties.isEmpty else { return }
    let others = try reads.fetch(CellRecord.self, "WHERE owner IN (SELECT value FROM json_each(?))", [KeyList.text(order.filter { table(of: $0) == nil })])
    for cell in others + tables.values.flatMap(\.others) + distantTables.values.flatMap(\.others) where properties.contains(cell.property) {
      if let value = cell.value { spare[cell.row, default: [:]][cell.property] = value }
    }
  }

  private mutating func loadSynced(_ reads: IndexReads) throws(FolioError) {
    // What synced blocks show depends on nothing but the reusable blocks a page names, and many pages name the same.
    var known = [Set<TemplateID>: SyncedContent]()
    for id in order {
      guard let page = pages[id] else { continue }
      let templates = Set(page.blocks.placed.values.compactMap(\.block.syncedTemplate))
      guard !templates.isEmpty else { continue }
      if page.record.place.container.isTemplate {
        synced[id] = try SyncedContent.load(on: id, in: reads)
      } else if let content = known[templates] {
        synced[id] = content
      } else {
        let content = try SyncedContent.load(on: id, in: reads)
        known[templates] = content
        synced[id] = content
      }
    }
  }

  private mutating func followLinks(_ options: ExportOptions, _ context: DatabaseContext, _ reads: IndexReads) throws {
    var shown = Set<ViewKey>()
    for id in order {
      self.shown(on: id).branches.visit { block in
        if let view = block.viewKey { shown.insert(view) }
        for target in block.targets {
          switch target {
          case .page(let page): linked.insert(page)
          case .block(let page, let block):
            linked.insert(page)
            anchors[page, default: []].insert(block)
          case .url, .date: break
          }
        }
      }
    }
    for key in shown.sorted(by: { ($0.database, $0.view?.text ?? "") < ($1.database, $1.view?.text ?? "") }) {
      try Task.checkCancellation()
      guard try pages[key.database] != nil || !reads.isTrashed(key.database) else { continue }
      views[key] = try DatabaseSnapshot.load(key.database, view: key.view, context: context, in: reads).map { ExportView($0, rowLimit: max(options.rowLimit, 1)) }
    }
    outside = try reads.labels(of: linked.filter { pages[$0] == nil }).mapValues(\.label.title)
  }

  // Asking.

  /// The table a row's values are in, whether its database is in the export or not.
  func table(of row: PageID) -> ExportTable? {
    guard case .database(let database) = pages[row]?.record.place.container else { return nil }
    return tables[database] ?? distantTables[database]
  }

  func isRoot(_ page: PageID) -> Bool { outermost.contains(page) }

  /// Whether a page is a row without anything a table has no place for. It is only a line of its database's table then, unless a text points to it.
  func isPlainRow(_ id: PageID, _ medium: ExportReach.Medium) -> Bool {
    guard let page = pages[id], case .database(let database) = page.record.place.container, tables[database] != nil, page.variant == .page else { return false }
    return page.blocks.isEmpty && page.children.isEmpty && page.tags.isEmpty && page.record.summary.isEmpty && !linked.contains(id)
      && (medium == .markdown ? !page.record.hasEmoji : page.record.icon == nil && page.record.cover == nil)
  }

  func shown(on page: PageID) -> ShownBlocks {
    guard let blocks = pages[page]?.blocks, !blocks.isEmpty else { return ShownBlocks() }
    return ShownBlocks(blocks.branches, synced[page])
  }

  /// What stands for the whole export: its one page, or the workspace.
  func title(_ scope: ExportScope, _ words: ExportWords) -> String {
    if case .workspace = scope { return workspaceName.isEmpty ? words.workspace : workspaceName }
    return roots.count == 1 ? words.title(pages[roots[0]]?.record.title ?? "") : words.pages
  }
}

/// The pages of an export: which, inside which, and in what order.
struct ExportSelection {
  private(set) var roots = [PageID]()
  private(set) var order = [PageRecord]()
  private(set) var children: [PageID: [PageID]] = [:]
  private(set) var trashed = 0

  init(_ forest: PageForest) {
    roots = forest.roots
    order = forest.live
    trashed = forest.trashed
    let outermost = Set(roots)
    for page in forest.live where !outermost.contains(page.id) { if let parent = page.place.container.parent { children[parent, default: []].append(page.id) } }
  }

  init(_ ids: [PageID], withSubpages: Bool, in reads: IndexReads) throws(FolioError) {
    let chosen = Set(ids)
    var known = Dictionary(try reads.fetch(PageRecord.self, "WHERE key IN (SELECT value FROM json_each(?))", [KeyList.text(ids)]).map { ($0.id, $0) }) { first, _ in first }
    for id in ids where known[id] == nil { throw .absent(id.ref) }
    var inside = [PageContainer: [PageRecord]]()
    var parents = [PageID: PageID]()
    var level = Array(chosen)
    while !level.isEmpty {
      let containers = level.flatMap { id in withSubpages ? [PageContainer.page(id), .database(id)] : [.database(id)] }
      let found = try reads.fetch(
        PageRecord.self, "WHERE owner IN (SELECT value FROM json_each(?)) ORDER BY owner, parent, rank, key", [KeyList.text(containers.map(ContainerKey.text))])
      level = []
      for page in found {
        guard page.trashedAt == nil else {
          trashed += 1
          continue
        }
        inside[page.place.container, default: []].append(page)
        parents[page.id] = page.place.container.parent
        if known.updateValue(page, forKey: page.id) == nil { level.append(page.id) }
      }
    }

    // A page chosen beside one it is inside comes with that one. Pages that two devices moved into one another have no outermost one; the first chosen counts as it.
    func isInsideAnother(_ id: PageID) -> Bool {
      var passed: Set<PageID> = [id]
      var next = parents[id]
      while let current = next, passed.insert(current).inserted {
        if chosen.contains(current) { return true }
        next = parents[current]
      }
      return false
    }
    var seen = Set<PageID>()
    func add(_ root: PageID) {
      guard let page = known[root], seen.insert(root).inserted else { return }
      roots.append(root)
      var stack = [page]
      while let page = stack.popLast() {
        order.append(page)
        let found = ((inside[.page(page.id)] ?? []) + (inside[.database(page.id)] ?? [])).filter { seen.insert($0.id).inserted }
        if !found.isEmpty { children[page.id] = found.map(\.id) }
        stack.append(contentsOf: found.reversed())
      }
    }
    for id in ids where !isInsideAnother(id) { add(id) }
    for id in ids { add(id) }
  }
}

/// All rows of a database, or some, with every value they have.
struct ExportTable: Sendable {
  private(set) var database: DatabaseContent
  /// The properties in the owner's order, then the tags and the times every row has.
  let fields: [DatabaseField]
  let rows: [PageID]
  let lookup: DatabaseLookup
  /// The values as they are stored, those that are worked out left out.
  private(set) var cells: [PageID: [PropertyID: CellValue]]
  /// What its rows have of other databases, and of properties that were deleted.
  let others: [CellRecord]
  private let positions: [PageID: Int]
  private let columns: [FieldKey: [ComputedValue]]

  init(_ id: PageID, _ selection: DatabaseEngine.Rows, _ context: DatabaseContext, _ reads: IndexReads) throws(FolioError) {
    let engine = try DatabaseEngine(id, reads: reads, context: context)
    let fields = engine.root.shape.properties.map { DatabaseField($0) } + [FieldKey.tags, .created, .edited].map { DatabaseField($0) }
    try engine.load(Set(fields.map(\.key)), of: selection)
    let columns = Dictionary(uniqueKeysWithValues: fields.map { ($0.key, engine.values($0.key, of: Array(engine.root.rows.indices))) })
    self.fields = fields.map { field in
      let shape = engine.shape(of: field)
      return field.shaped(shape == .unknown ? columns[field.key]?.lazy.compactMap(\.shape).first ?? .unknown : shape)
    }
    self.columns = columns
    database = try reads.databaseContent(of: id)
    rows = engine.root.rows.map(\.id)
    positions = engine.root.index
    lookup = DatabaseLookup(engine)
    let found: [CellRecord] =
      switch selection {
      case .all: try reads.fetch(CellRecord.self, "WHERE owner IN (SELECT key FROM \(IndexTable.name(of: .page)) WHERE owner = ?)", [ContainerKey.text(.database(id))])
      case .some(let rows, _): try reads.fetch(CellRecord.self, "WHERE owner IN (SELECT value FROM json_each(?))", [KeyList.text(rows)])
      }
    let known = Set(database.properties.map(\.id))
    cells = found.reduce(into: [:]) { cells, cell in if let value = cell.value, known.contains(cell.property) { cells[cell.row, default: [:]][cell.property] = value } }
    others = found.filter { !known.contains($0.property) }
  }

  /// The far side of a two-way relation holds its links itself where the export does not have the other one.
  fileprivate mutating func keepLinks(without exported: Set<PropertyID>, _ reads: IndexReads) throws(FolioError) {
    for (index, property) in database.properties.enumerated() {
      guard let near = try reads.nearSide(of: property), !exported.contains(near.id) else { continue }
      let links = try reads.links(from: near)
      database.properties[index].config.mirrors = nil
      for row in rows { cells[row, default: [:]][property.id] = links[row].map { .relation($0) } }
    }
  }

  var properties: ArraySlice<DatabaseField> { fields.dropLast(3) }

  func value(_ field: FieldKey, of row: PageID) -> ComputedValue { positions[row].flatMap { columns[field]?[$0] } ?? .empty }
}

/// What a page shows of a database: the rows a view lets through, in its order and up to a limit.
struct ExportView: Sendable {
  let database: PageID
  let title: String
  let fields: [DatabaseField]
  let rows: [DatabaseRow]
  let total: Int
  let lookup: DatabaseLookup
  /// Whether a plain table says all the view does.
  let isPlain: Bool

  init(_ snapshot: DatabaseSnapshot, rowLimit: Int) {
    var rows = snapshot.rows
    if !snapshot.groups.isEmpty {
      // A hidden group is folded in a table, and off a board altogether.
      var seen = Set<PageID>()
      rows = snapshot.groups.filter { !$0.isHidden || snapshot.layout != .board }.flatMap(\.rows).filter { seen.insert($0.id).inserted }
    }
    database = snapshot.database
    title = snapshot.page.title
    // What a board, a calendar or a sum goes by is said too where the view does not show it.
    let used = Set(rows.first?.values.keys.map(\.self) ?? [])
    fields = snapshot.fields.filter { $0.isVisible || (used.contains($0.key) && $0.form.type != .files) }
    self.rows = Array(rows.prefix(rowLimit))
    total = rows.count
    lookup = snapshot.lookup
    isPlain = snapshot.view.layout == .table && snapshot.groups.isEmpty && snapshot.calculations.isEmpty
  }
}

/// A page's blocks as it shows them: synced blocks give way to what they show, and what two devices' edits left inside a block that holds nothing stands after it.
struct ShownBlocks: Sendable {
  /// How deep synced blocks may show one another.
  private static let deepest = 4

  private(set) var branches = [BlockBranch]()
  /// Synced blocks that gave way to a copy, and those with nothing to show.
  private(set) var copies = 0
  private(set) var empty = 0
  private var synced: SyncedContent?

  init() {}

  init(_ branches: [BlockBranch], _ synced: SyncedContent?) {
    self.synced = synced
    self.branches = expand(branches, 0, inside: [])
  }

  /// What a synced block shows goes no deeper than anything else does.
  private mutating func expand(_ branches: [BlockBranch], _ depth: Int, inside path: [TemplateID]) -> [BlockBranch] {
    var result = [BlockBranch]()
    result.reserveCapacity(branches.count)
    for branch in branches {
      let block = branch.block
      switch block.type.known {
      case .synced:
        if path.count < Self.deepest, let template = block.attributes.template, case .shown(let source) = synced?.state(of: template, inside: path) {
          copies += 1
          result += expand(source.blocks.branches(atMost: FlatBranches.deepest - depth), depth, inside: path + [template])
        } else if branch.children.isEmpty {
          empty += 1
        }
        result += expand(branch.children, depth, inside: path)
      case .table:
        let rows = branch.children.filter { $0.block.type == .tableRow }
        result.append(Self.table(block, rows.map(\.block)))
        result += expand(rows.flatMap(\.children) + branch.children.filter { $0.block.type != .tableRow }, depth, inside: path)
      case .tableRow:
        result.append(Self.table(Block(id: block.id, .table), [block]))
        result += expand(branch.children, depth, inside: path)
      case let type? where !type.acceptsChildren && type != .columns:
        result.append(BlockBranch(block))
        result += expand(branch.children, depth, inside: path)
      default: result.append(BlockBranch(block, branch.children.isEmpty ? [] : expand(branch.children, depth + 1, inside: path)))
      }
    }
    return result
  }

  /// A table with a column for every cell there is, as the page shows one whose columns another device took away.
  private static func table(_ block: Block, _ rows: [Block]) -> BlockBranch {
    var block = block
    var known = Set<String>()
    let declared = block.attributes.tableColumns.filter { known.insert($0.id).inserted }
    let lost = Set(rows.flatMap(\.attributes.cells.keys)).subtracting(known).sorted().map { TableColumn(id: $0) }
    if declared.count < block.attributes.tableColumns.count || !lost.isEmpty { block.attributes.tableColumns = declared + lost }
    return BlockBranch(block, rows.map { BlockBranch($0) })
  }
}

extension [BlockBranch] {
  /// Every block, each before what is in it.
  func visit(_ body: (Block) -> Void) {
    for branch in self {
      body(branch.block)
      branch.children.visit(body)
    }
  }
}

extension PageRecord {
  var hasEmoji: Bool { if case .emoji = icon { true } else { false } }
}

extension Block {
  /// The view a database block shows.
  var viewKey: ExportContent.ViewKey? { type == .databaseView ? attributes.page.map { ExportContent.ViewKey(database: $0, view: attributes.view) } : nil }

  /// Every text of the block a reader sees.
  var texts: [RichText] {
    guard !attributes.isEmpty else { return text.isEmpty ? [] : [text] }
    return [text, attributes.caption] + (type == .tableRow ? attributes.cells.sorted { ($0.key.count, $0.key) < ($1.key.count, $1.key) }.map(\.value) : [])
  }

  /// What the block points to, the page of a page link and the database of a view among it.
  var targets: [InlineTarget] { texts.flatMap(\.targets) + (type == .pageLink || type == .databaseView ? attributes.page.map { [.page($0)] } ?? [] : []) }
}
