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

  /// The page of a line that has no file, or one the owner made something else than a row of.
  private mutating func addRow(_ page: PageRecord, _ item: Int, to database: Int) throws -> Int {
    if let known = recorded.flatMap({ places[$0.ids(page.id)] }) { return known }
    return try add(ImportNode(id: recorded?.ids(page.id) ?? moment.newID(), variant: .page, parent: database, name: page.title, folder: nodes[database].folder, item: item))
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

  /// A value as it stands in a file, but for line breaks, the space around it and what no line shows.
  private static func told(_ text: String) -> String { text.withPlainBreaks.withoutControls.trimmingCharacters(in: .whitespacesAndNewlines) }

  // Pages.

  mutating func applyRecord() {
    guard let record, let recorded else { return }
    var found = Set<Int>()
    for node in nodes.indices {
      guard let item = nodes[node].item, let content = recorded[record.items[item]] else { continue }
      found.insert(item)
      let entry = record.items[item]
      if let path = entry.path, nodes[node].file == nil { notes.add(.missingPage, ImportPath.joined(record.base, path)) }
      if let path = entry.table, nodes[node].tables.isEmpty { notes.add(.missingPage, ImportPath.joined(record.base, path)) }
      let line = nodes[node].row.flatMap { row in nodes[node].parent.flatMap { nodes[$0].table?.rows[row].title } }
      apply(content, entry, line: line, to: node)
    }
    for (index, item) in record.items.enumerated() where !found.contains(index) {
      if let path = item.path ?? item.table ?? item.folder { notes.add(.missingPage, ImportPath.joined(record.base, path)) }
    }
  }

  private mutating func apply(_ content: PageContent, _ item: ExportSidecar.Item, line: String?, to node: Int) {
    let page = content.page
    let file = nodes[node].content
    let isUnchanged = nodes[node].file == nil || file.isUnchanged
    /// What the file does not say was taken out if the file would have said it, and else is as it was.
    func left<Value>(_ value: Value, _ none: Value, isWritten: Bool) -> Value { file.hasHead && isWritten ? none : value }
    var own = file
    own.layout = page.layout
    own.layout.defaultTemplate = nil
    own.isLocked = page.isLocked
    own.createdAt = Self.time(page.createdAt, isUnchanged ? nil : file.createdAt)
    own.editedAt = Self.time(page.editedAt, isUnchanged ? nil : file.editedAt)
    own.title = page.title
    let tags = item.tags.compactMap { record?.tags[$0]?.name }
    if isUnchanged {
      (own.icon, own.cover, own.summary, own.tags, own.table) = (page.icon, page.cover, page.summary, tags, nil)
      // The name of a folder or table is all its files say of it.
      if nodes[node].file == nil, nodes[node].isRenamed { own.title = nodes[node].name }
    } else {
      let isEmoji = if case .emoji = page.icon { true } else { false }
      own.icon = file.icon ?? left(page.icon, nil, isWritten: isEmoji)
      own.cover = file.cover ?? page.cover
      own.summary = file.summary.map { RowMatcher.exact($0) == RowMatcher.exact(page.summary) ? page.summary : $0 } ?? left(page.summary, "", isWritten: !page.summary.isEmpty)
      own.tags = file.tags.map { $0.map(RowMatcher.exact) == tags.map(RowMatcher.exact) ? tags : $0 } ?? left(tags, [], isWritten: !tags.isEmpty)
      takeTitle(of: &own, file.title, page.title)
    }
    if let line, own.title == page.title, RowMatcher.exact(line) != RowMatcher.exact(page.title) { own.title = line }
    nodes[node].content = own
    // The values a page has of a database it is in no more, for when it comes back. Those of the one it is in are read with its table.
    let database = nodes[node].row == nil ? nil : nodes[node].parent.map { nodes[$0].id }
    let columns = Set(database.flatMap { recorded?[page: $0]?.database?.properties.map(\.id) } ?? [])
    for (property, value) in content.cells where recorded?.properties.contains(property) ?? false && !columns.contains(property) { nodes[node].cells[property] = shown(value) }
    mergeBlocks(of: node, item, content)
  }

  /// The title stands in a file twice, and an editor that hides the front matter shows only the heading.
  private func takeTitle(of page: inout ImportedPage, _ told: String?, _ title: String) {
    let first = page.branches.first.flatMap { $0.block.type == .heading1 && $0.children.isEmpty && !$0.block.text.isBlank ? RowMatcher.exact($0.block.text.plain) : nil }
    if let told, RowMatcher.exact(told) != RowMatcher.exact(title) {
      page.title = told
      if first == RowMatcher.exact(title) { page.branches.removeFirst() }
    } else if let first, page.hasHead, !title.isEmpty, first != RowMatcher.exact(title), first != page.told?.first.map({ RowMatcher.exact($0.block.text.plain) }) {
      page.title = page.branches.removeFirst().block.text.plain
    }
  }

  /// A file gives times to the minute.
  private static func time(_ exact: Int64, _ told: Int64?) -> Int64 {
    guard let told, told / 60_000 != exact / 60_000 else { return exact }
    return told
  }

  /// Brings back what the text of the page cannot say.
  private mutating func mergeBlocks(of node: Int, _ item: ExportSidecar.Item, _ content: PageContent) {
    let file = nodes[node].content
    guard item.blocks != nil, let told = file.told ?? (file.isUnchanged ? file.branches : nil) else { return }
    let own = content.blocks.branches
    let (places, outside) = (places, outside)
    var merge = BlockMerge(isPage: { places[$0] != nil || outside.pages.contains($0) }, isTemplate: { outside.templates.contains($0) }, files: recorded?.files ?? [])
    var branches = merge.merged(own, told: told, now: file.branches)
    var (kept, lost) = (merge.kept, merge.lost)
    if file.isUnchanged, own.allSatisfy(merge.isKnown) { (branches, kept, lost) = (own, Set(content.blocks.placed.keys), 0) }
    nodes[node].content.branches = branches
    nodes[node].content.kept = kept
    nodes[node].content.headings = HeadingNames(title: item.page.title, told).mapped(merge.ids)
    if lost > 0 { notes.add(.detailsLost, path(of: node), count: lost) }
    for (page, count) in merge.ignored.sorted(by: { $0.key < $1.key }) { notes.add(.changesIgnored, path(of: node), places[page].map { title(of: $0) } ?? "", count: count) }
  }

  // Columns.

  mutating func makeRecordedColumns(of database: Int, _ table: ImportedTable, _ reader: ColumnReader) {
    guard let record, let recorded, let own = nodes[database].item, let content = recorded[record.items[own]] else { return }
    var known = content.database ?? DatabaseContent()
    let places = Dictionary(uniqueKeysWithValues: known.properties.enumerated().map { ($1.id, $0) })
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
        if let page = node.map({ nodes[$0].content }), page.hasHead, !page.isUnchanged {
          let told = places[property.id].flatMap { page.fields[$0] }.map(Self.told) ?? ""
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
