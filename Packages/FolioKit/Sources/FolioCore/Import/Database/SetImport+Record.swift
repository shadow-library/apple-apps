import Foundation

/// What the app's own record beside an export adds to its files. A file wins wherever it says something else than it did when it was written.
extension SetImport {
  // Rows.

  /// The lines of the table are the rows of the record as long as the titles and values they hold say so. A row that has neither a line nor a file any more was taken
  /// out on purpose.
  mutating func matchRecordedRows(_ table: inout ImportedTable, of database: Int, with pages: [Int]) throws {
    guard let record, let own = nodes[database].item else { return }
    let fields = (record.items[own].database?.properties ?? []).sorted { ($0.rank, $0.id) < ($1.rank, $1.id) }
    let columns = Self.pairs(table.columns.map(\.name), fields)
    let nodeOf = Dictionary(pages.compactMap { node in nodes[node].item.map { ($0, node) } }) { first, _ in first }

    var open = Array(table.rows.indices)
    var free = record.rows[record.items[own].page.id] ?? []
    func pair(_ line: (Int) -> String?, _ item: (Int) -> String?) throws {
      guard !open.isEmpty, !free.isEmpty else { return }
      var waiting = [String: [Int]]()
      for row in free.reversed() { if let key = item(row) { waiting[key, default: []].append(row) } }
      var taken = Set<Int>()
      for row in open {
        guard let key = line(row), let found = waiting[key]?.popLast() else { continue }
        taken.insert(found)
        table.rows[row].node = try nodeOf[found] ?? addRow(record.items[found].page, found, to: database)
      }
      open.removeAll { table.rows[$0].node != nil }
      free.removeAll { taken.contains($0) }
    }
    func values(_ row: Int) -> [String] { columns.map { Self.told(table.rows[row].cells[$0.column].plain) } }
    func written(_ item: Int) -> [String] { columns.map { Self.told(record.items[item].written[fields[$0.property].id] ?? "") } }
    func title(_ item: Int) -> String { RowMatcher.exact(record.items[item].page.title) }
    func list(_ parts: [String]) -> String? { parts.allSatisfy(\.isEmpty) ? nil : parts.joined(separator: "\u{1F}") }
    try pair({ list([RowMatcher.exact(table.rows[$0].title)] + values($0)) ?? "" }, { list([title($0)] + written($0)) ?? "" })
    try pair({ list([RowMatcher.exact(table.rows[$0].title)]) }, { list([title($0)]) })
    try pair({ list(values($0)) }, { list(written($0)) })
  }

  private mutating func addRow(_ page: PageRecord, _ item: Int, to database: Int) throws -> Int {
    try add(ImportNode(id: recorded?.ids(page.id) ?? moment.newID(), variant: .page, parent: database, name: page.title, folder: nodes[database].folder, item: item))
  }

  /// Which column is which property: those of one name in turn, and a column of another name that stands where a property with values of its own did was renamed.
  private static func pairs(_ columns: [String], _ properties: [PropertyRecord]) -> [(column: Int, property: Int)] {
    var byName = [String: [Int]]()
    for (index, property) in properties.enumerated().reversed() { byName[OptionList.key(property.name), default: []].append(index) }
    var found = columns.map { byName[OptionList.key($0)]?.popLast() }
    var open = Set(byName.values.joined().filter { properties[$0].holdsValues })
    func pair(_ column: Int, _ property: Int?) {
      if found[column] == nil, let property, open.remove(property) != nil { found[column] = property }
    }
    for column in columns.indices { pair(column, column == 0 ? 0 : found[column - 1].map { $0 + 1 }) }
    for column in columns.indices.reversed() { pair(column, column == columns.count - 1 ? properties.count - 1 : found[column + 1].map { $0 - 1 }) }
    return found.enumerated().compactMap { column, property in property.map { (column, $0) } }
  }

  /// A value as it stands in a file, line breaks and the space around it aside.
  private static func told(_ text: String) -> String { text.withPlainBreaks.trimmingCharacters(in: .whitespacesAndNewlines) }

  // Pages.

  mutating func applyRecord() {
    guard let record, let recorded else { return }
    let exact = exactPages()
    var found = Set<Int>()
    for node in nodes.indices {
      guard let item = nodes[node].item, let content = recorded[record.items[item]] else { continue }
      found.insert(item)
      let entry = record.items[item]
      if let path = entry.path, nodes[node].file == nil { notes.add(.missingPage, ImportPath.joined(record.base, path)) }
      if let path = entry.table, nodes[node].tables.isEmpty { notes.add(.missingPage, ImportPath.joined(record.base, path)) }
      let line = nodes[node].row.flatMap { row in nodes[node].parent.flatMap { nodes[$0].table?.rows[row].title } }
      apply(content, entry, line: line, exact, to: node)
    }
    for (index, item) in record.items.enumerated() where !found.contains(index) {
      if let path = item.path ?? item.table ?? item.folder { notes.add(.missingPage, ImportPath.joined(record.base, path)) }
    }
  }

  private mutating func apply(_ content: PageContent, _ item: ExportSidecar.Item, line: String?, _ exact: [Int: [BlockBranch]], to node: Int) {
    let page = content.page
    let file = nodes[node].content
    let isUnchanged = nodes[node].file == nil || file.isUnchanged
    var own = file
    own.icon = isUnchanged ? page.icon : file.icon ?? page.icon
    own.cover = isUnchanged ? page.cover : file.cover ?? page.cover
    own.summary = isUnchanged || file.summary.isEmpty ? page.summary : file.summary
    if isUnchanged || file.tags.isEmpty { own.tags = item.tags.compactMap { record?.tags[$0]?.name } }
    own.layout = page.layout
    own.layout.defaultTemplate = nil
    own.isLocked = page.isLocked
    own.createdAt = Self.time(page.createdAt, isUnchanged ? nil : file.createdAt)
    own.editedAt = Self.time(page.editedAt, isUnchanged ? nil : file.editedAt)
    own.title = page.title
    if !isUnchanged, let title = file.title, RowMatcher.exact(title) != RowMatcher.exact(page.title) {
      own.title = title
      // The old title is still the first heading when only the front matter was changed.
      if let first = own.branches.first, first.block.type == .heading1, RowMatcher.exact(first.block.text.plain) == RowMatcher.exact(page.title) { own.branches.removeFirst() }
    } else if let line, RowMatcher.exact(line) != RowMatcher.exact(page.title) {
      own.title = line
    }
    if let branches = exact[node] { own.branches = relinked(branches, like: file.branches, exact) }
    nodes[node].content = own
  }

  /// A file gives times to the minute.
  private static func time(_ exact: Int64, _ told: Int64?) -> Int64 {
    guard let told, told / 60_000 != exact / 60_000 else { return exact }
    return told
  }

  /// The blocks the record has for pages whose text cannot say all of them, as long as the text is the one it was written with.
  private func exactPages() -> [Int: [BlockBranch]] {
    var exact = [Int: [BlockBranch]]()
    for node in nodes.indices where nodes[node].content.isUnchanged {
      guard let item = nodes[node].item.flatMap({ record?.items[$0] }), item.blocks != nil, let branches = recorded?[item]?.blocks.branches, isWhole(branches) else { continue }
      exact[node] = branches
    }
    return exact
  }

  /// A link to a heading names its block, and the blocks of a page that was read from its file have new ids. The text has the same links in the same order, and in it
  /// they name the heading.
  private func relinked(_ branches: [BlockBranch], like file: [BlockBranch], _ exact: [Int: [BlockBranch]]) -> [BlockBranch] {
    var hasBlocks = false
    var count = 0
    _ = branches.mappingPages { target in
      if case .block = target { hasBlocks = true }
      count += 1
      return target
    }
    guard hasBlocks else { return branches }
    var named = [InlineTarget]()
    _ = file.mappingPages { target in
      named.append(target)
      return target
    }
    guard named.count == count else { return branches }
    var turn = -1
    return branches.mappingPages { target in
      turn += 1
      guard case .block(let page, _) = target, case .block(page, _) = named[turn], let node = places[page], exact[node] == nil else { return target }
      return named[turn]
    }
  }

  /// Whether everything the blocks show from elsewhere is there to be shown. The file has it as words, which are better than an empty place.
  private func isWhole(_ branches: [BlockBranch]) -> Bool {
    branches.allSatisfy { branch in
      let block = branch.block
      let isShown: Bool =
        switch block.type.known {
        case .synced: block.attributes.template.map { outside.templates.contains($0) } ?? true
        case .databaseView, .pageLink: block.attributes.page.map { places[$0] != nil || outside.pages.contains($0) } ?? true
        default: true
        }
      return isShown && isWhole(branch.children)
    }
  }

  // Columns.

  mutating func makeRecordedColumns(of database: Int, _ table: ImportedTable, _ reader: ColumnReader) {
    guard let record, let recorded, let own = nodes[database].item, let content = recorded[record.items[own]] else { return }
    var known = content.database ?? DatabaseContent()
    let old = (record.items[own].database?.properties ?? []).reduce(into: [PropertyID: PropertyID]()) { $0[recorded.ids($1.id)] = $1.id }
    let hasTable = !nodes[database].tables.isEmpty && !table.columns.isEmpty
    var columnOf = [PropertyID: Int]()
    for pair in Self.pairs(table.columns.map(\.name), known.properties) {
      columnOf[known.properties[pair.property].id] = pair.column
      known.properties[pair.property].name = table.columns[pair.column].name
    }
    if hasTable { known.properties.removeAll { columnOf[$0.id] == nil } }
    let isText = lost(known.properties)
    let paired = Set(columnOf.values)

    var maker = DatabaseMaker(nodes[database].id, moment, words: options.words, known)
    for property in known.properties {
      let rows = table.rows.map { row in row.node.flatMap { node in nodes[node].item.map { (node: node, item: record.items[$0]) } } }
      /// What the files say now, where it is not what they said.
      func change(_ row: Int, _ line: String?) -> String? {
        let written = rows[row].flatMap { $0.item.written[old[property.id] ?? property.id] }.map(Self.told) ?? ""
        let node = table.rows[row].node
        let isEdited = node.map { nodes[$0].file != nil && !nodes[$0].content.isUnchanged } ?? false
        if isEdited, let own = node.flatMap({ nodes[$0].content.values.first { OptionList.key($0.column.name) == OptionList.key(property.name) } }) {
          let told = Self.told(own.cell.plain)
          if told != written { return told }
        }
        return line.map(Self.told).flatMap { $0 == written ? nil : $0 }
      }
      let lines = columnOf[property.id].map { column in table.rows.map { $0.cells[column].plain } }
      if isText.contains(property.id) {
        // What it leads to is in neither the files nor the workspace, so only its words are left.
        let written = rows.indices.map { row in change(row, lines?[row]) ?? rows[row].flatMap { $0.item.written[old[property.id] ?? property.id] } ?? "" }
        notes.add(property.type == .relation ? .relationAsText : .computedValues, path(of: database), property.name)
        maker.change(property.id) { record in
          record.type = .known(.text)
          record.config = PropertyConfig()
        }
        for (row, words) in written.enumerated() where !words.isEmpty { if let node = table.rows[row].node { nodes[node].cells[property.id] = .text(RichText(words)) } }
        continue
      }
      guard property.holdsValues, let type = property.type.known else {
        let ignored = table.rows.indices.count { change($0, lines?[$0]) != nil }
        if ignored > 0 { notes.add(.changesIgnored, path(of: database), property.name, count: ignored) }
        continue
      }
      var changed = [Int: String]()
      for row in table.rows.indices {
        guard let node = table.rows[row].node else { continue }
        if let words = change(row, lines?[row]) {
          changed[row] = words
        } else if let value = rows[row].flatMap({ recorded[$0.item]?.cells[property.id] }).flatMap(shown) {
          nodes[node].cells[property.id] = value
        }
      }
      if !changed.isEmpty { put(changed, into: property, type, of: table, &maker, reader, database) }
    }
    maker.columns = []
    add(table.columns.indices.filter { !paired.contains($0) }, of: table, to: &maker, reader, database)
    nodes[database].database = mapTags(maker.content)
  }

  /// A recorded value without the rows that are gone.
  private func shown(_ value: CellValue) -> CellValue? {
    guard case .relation(let pages) = value else { return value }
    let left = pages.filter { places[$0] != nil || outside.pages.contains($0) }
    return left.isEmpty ? nil : .relation(left)
  }

  /// Relations to a database that is not there, and whatever is worked out through them.
  private func lost(_ properties: [PropertyRecord]) -> Set<PropertyID> {
    var waiting = properties.filter { property in
      property.type == .relation && property.config.relatedDatabase.map { places[$0] == nil && !outside.pages.contains($0) } ?? false
    }.map(\.id)
    guard !waiting.isEmpty else { return [] }
    var readers = [PropertyID: [PropertyID]]()
    for property in properties {
      switch property.type.known {
      case .rollup: if let relation = property.config.rollupRelation { readers[relation, default: []].append(property.id) }
      case .formula:
        // A formula names properties by id, in braces.
        for part in property.config.formula.split(separator: "{") {
          if let read = PropertyID(String(part.prefix { $0 != "}" })) { readers[read, default: []].append(property.id) }
        }
      default: break
      }
    }
    var lost = Set(waiting)
    while let next = waiting.popLast() { waiting += (readers[next] ?? []).filter { lost.insert($0).inserted } }
    return lost
  }

  /// Reads values the owner changed in the files as what the property holds. What is none of it stands in a text column beside it.
  private mutating func put(
    _ changed: [Int: String], into property: PropertyRecord, _ type: PropertyType, of table: ImportedTable, _ maker: inout DatabaseMaker, _ reader: ColumnReader, _ database: Int
  ) {
    let cells = table.rows.indices.map { ImportCell(changed[$0] ?? "") }
    var kinds = [ImportWarning.Kind]()
    let read: [ReadColumn]
    if type == .relation {
      read = related(property, cells, asText: reader.asText) { kinds.append($0) }
    } else {
      read = reader.read(HTMLTable.Column(name: property.name, type: type), cells) { kinds.append($0) }
    }
    for kind in kinds { notes.add(kind, path(of: database), property.name) }
    for (index, column) in read.enumerated() where !column.values.isEmpty {
      var id = property.id
      if index == 0, column.type == type {
        maker.addOptions(column.options, to: id, isStatus: type == .status)
      } else {
        var words = column
        if index == 0 { words.name = "\(property.name) (\(reader.asText))" }
        id = maker.add(words)
      }
      for (row, value) in maker.values(of: column, id) { if let node = table.rows[row].node { nodes[node].cells[id] = value } }
    }
  }

  /// The rows a list of titles names.
  private func related(_ property: PropertyRecord, _ cells: [ImportCell], asText: String, note: (ImportWarning.Kind) -> Void) -> [ReadColumn] {
    var column = ReadColumn(name: property.name, type: .relation, config: property.config)
    var second = ReadColumn(name: "\(property.name) (\(asText))", type: .text)
    let rows = property.config.relatedDatabase.flatMap { places[$0] }.flatMap { nodes[$0].table?.rows.compactMap(\.node) } ?? []
    let titled = Dictionary(rows.map { (RowMatcher.exact(title(of: $0)), nodes[$0].id) }) { first, _ in first }
    for (row, cell) in cells.enumerated() where !cell.isEmpty {
      let parts = cell.plain.split(separator: ",", omittingEmptySubsequences: false).map(String.init)
      var pages = [PageID]()
      var index = 0
      while index < parts.count {
        // A title may hold commas itself.
        let end = (index + 1...min(parts.count, index + 8)).first { titled[RowMatcher.exact(parts[index..<$0].joined(separator: ","))] != nil }
        guard let end, let page = titled[RowMatcher.exact(parts[index..<end].joined(separator: ","))] else { break }
        if !pages.contains(page) { pages.append(page) }
        index = end
      }
      if index == parts.count { column.values[row] = .value(.relation(pages)) } else { second.values[row] = .value(.text(RichText(cell.plain))) }
    }
    guard !second.values.isEmpty else { return [column] }
    note(.relationAsText)
    return [column, second]
  }

  /// The filters of the record's views name its own tags.
  private func mapTags(_ database: DatabaseContent) -> DatabaseContent {
    let ids = (record?.tags ?? [:]).mapValues { TagName.id(for: $0.name) }
    var database = database
    database.views = database.views.map { $0.mappingTags { ids[$0] } }
    return database
  }
}

extension PropertyRecord {
  /// Whether its values are its own, not worked out from others or the other side of a relation.
  fileprivate var holdsValues: Bool { type.known.map { !$0.isComputed } ?? false && config.mirrors == nil }
}

extension [BlockBranch] {
  /// Goes over every page and block the texts name, in reading order.
  fileprivate func mappingPages(in columns: [String] = [], _ change: (InlineTarget) -> InlineTarget) -> [BlockBranch] {
    func mapped(_ text: RichText) -> RichText { text.mappingTargets { $0.page == nil ? $0 : change($0) } }
    return map { branch in
      var block = branch.block
      if !block.text.isEmpty { block.text = mapped(block.text) }
      if !block.attributes.caption.isEmpty { block.attributes.caption = mapped(block.attributes.caption) }
      if block.type == .tableRow {
        var cells = block.attributes.cells
        for column in columns { if let text = cells[column] { cells[column] = mapped(text) } }
        block.attributes.cells = cells
      }
      return BlockBranch(block, branch.children.mappingPages(in: block.attributes.tableColumns.map(\.id), change))
    }
  }
}

extension ViewRecord {
  /// The view with other tags in its filter and among its hidden groups; one without another is left out.
  func mappingTags(_ other: (TagID) -> TagID?) -> ViewRecord {
    var view = self
    view.filter = filter?.mappingTags(other)
    if let hidden = grouping?.hidden, grouping?.field == .tags { view.grouping?.hidden = hidden.map { name in TagID(name).flatMap(other)?.text ?? name } }
    return view
  }
}

extension FilterNode {
  fileprivate func mappingTags(_ other: (TagID) -> TagID?) -> FilterNode {
    switch self {
    case .all(let nodes): .all(nodes.map { $0.mappingTags(other) })
    case .any(let nodes): .any(nodes.map { $0.mappingTags(other) })
    case .unknown: self
    case .condition(let condition):
      if case .tags(let tags) = condition.operand { .condition(FilterCondition(condition.field, condition.comparison, .tags(tags.compactMap(other)))) } else { self }
    }
  }
}
