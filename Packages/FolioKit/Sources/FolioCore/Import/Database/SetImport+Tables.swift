import Foundation

extension SetImport {
  /// Makes databases of the tables that stand for one in a web page, and puts a view of it in each table's place.
  mutating func adoptTables() throws {
    let shown = nodes.indices.filter { !nodes[$0].content.tables.isEmpty }
    // A page that is nothing but the table of a database is that database.
    for node in shown {
      guard nodes[node].content.tables.count == 1, let block = nodes[node].content.tables[0].block, nodes[node].variant == .page,
        nodes[node].content.branches.allSatisfy({ $0.block.id == block || ($0.children.isEmpty && $0.block.type == .paragraph && $0.block.text.isBlank) }),
        nodes[node].parent.map({ nodes[$0].variant != .database }) ?? true
      else { continue }
      nodes[node].variant = .database
    }
    var tables = [Int: [ImportedTable]]()
    var inside = [Int: [Int]]()
    for node in nodes.indices where nodes[node].variant == .database { if let parent = nodes[node].parent { inside[parent, default: []].append(node) } }
    for node in shown {
      try Task.checkCancellation()
      for table in nodes[node].content.tables {
        let rows = ImportedTable(table) { cell in cell.rich?.text.targets.lazy.compactMap(\.page).first.flatMap { places[$0] } }
        let database = try database(of: rows, table.title, on: node, &inside)
        tables[database, default: []].append(rows)
        if let block = table.block { nodes[node].content.views[block] = database }
      }
      nodes[node].content.tables = []
    }
    for (database, tables) in tables {
      var table = nodes[database].table ?? ImportedTable()
      nodes[database].table = nil
      try table.merge(tables)
      nodes[database].table = table
    }
  }

  /// The database a table shows: the one its rows are in, one of its name on the page, or a new one. `inside` are the databases in each page.
  private mutating func database(of table: ImportedTable, _ title: String?, on page: Int, _ inside: inout [Int: [Int]]) throws -> Int {
    var counts = [Int: Int]()
    for row in table.rows { if let holder = row.node.flatMap({ nodes[$0].parent }) { counts[holder, default: 0] += 1 } }
    let holder = counts.max { ($0.value, $1.key) < ($1.value, $0.key) }?.key
    if let holder, nodes[holder].variant == .database { return holder }
    if let holder, nodes[holder].variant == .folder {
      nodes[holder].variant = .database
      if let parent = nodes[holder].parent { inside[parent, default: []].append(holder) }
      return holder
    }
    if nodes[page].variant == .database { return page }
    if let title {
      let key = OptionList.key(title)
      if let known = inside[page]?.first(where: { OptionList.key(self.title(of: $0)) == key }) { return known }
    }
    let database = try add(ImportNode(id: moment.newID(), variant: .database, parent: page, name: title ?? options.words.database, folder: nodes[page].folder))
    inside[page, default: []].append(database)
    for row in table.rows { if let node = row.node, nodes[node].parent == page { nodes[node].parent = database } }
    return database
  }

  /// Puts what is in a folder that several pages of one name share where it belongs: with the database that has it as a row, or with the page that names it.
  mutating func settleOwners() {
    let shared = owners.filter { $0.value.count > 1 }
    guard !shared.isEmpty else { return }
    var rows = [Int: Set<Int>]()
    var titles = [Int: Set<String>]()
    var mentions = [Int: Set<Int>]()
    for holder in Set(shared.values.joined()) {
      rows[holder] = Set(nodes[holder].table?.rows.compactMap(\.node) ?? [])
      titles[holder] = Set(nodes[holder].table?.rows.map { RowMatcher.exact($0.title) } ?? [])
      mentions[holder] = Set(nodes[holder].content.mentions)
    }
    for node in nodes.indices {
      guard let holders = shared[nodes[node].folder], nodes[node].parent == holders[0] else { continue }
      let title = RowMatcher.exact(title(of: node))
      let holder =
        holders.first { rows[$0]?.contains(node) ?? false } ?? holders.first { nodes[node].variant == .page && titles[$0]?.contains(title) ?? false }
        ?? holders.first { mentions[$0]?.contains(node) ?? false }
      if let holder, !isInside(holder, node) { nodes[node].parent = holder }
    }
  }

  // Rows.

  /// Sees that every line of a table is a page and every page in a database a line of its table.
  mutating func matchRows() throws {
    var inside = [Int: [Int]]()
    for (node, page) in nodes.enumerated() { if let parent = page.parent, page.variant == .page { inside[parent, default: []].append(node) } }
    for database in nodes.indices where nodes[database].variant == .database {
      try Task.checkCancellation()
      var table = nodes[database].table ?? ImportedTable()
      nodes[database].table = nil
      if nodes[database].item != nil {
        try matchRecordedRows(&table, of: database, with: inside[database] ?? [])
      } else {
        takeLinkedRows(of: database, &table)
        let linked = Set(table.rows.compactMap(\.node))
        var matcher = RowMatcher()
        matcher.match(&table, with: (inside[database] ?? []).filter { !linked.contains($0) && nodes[$0].parent == database }.map { page(for: $0, in: table) })
        if matcher.guesses > 0 { notes.add(.unclearRows, path(of: database), count: matcher.guesses) }
      }
      try fill(&table, of: database, with: inside[database] ?? [])
      nodes[database].table = table
    }
  }

  private func page(for node: Int, in table: ImportedTable) -> RowMatcher.Page {
    var values = [Int: String]()
    for (column, cell) in nodes[node].content.values { if let place = table.column(named: column.name), !cell.isEmpty { values[place] = RowMatcher.comparable(cell.plain) } }
    return RowMatcher.Page(node: node, title: title(of: node), values: values)
  }

  /// A web page says which page each row is. One in another place moves here, and one that is a row elsewhere stays there.
  private mutating func takeLinkedRows(of database: Int, _ table: inout ImportedTable) {
    var taken = Set<Int>()
    table.rows.removeAll { row in
      guard let node = row.node, let parent = nodes[node].parent else { return false }
      return parent != database && nodes[parent].variant == .database
    }
    for index in table.rows.indices {
      guard let node = table.rows[index].node else { continue }
      if nodes[node].variant == .page, !isInside(database, node), taken.insert(node).inserted { nodes[node].parent = database } else { table.rows[index].node = nil }
    }
  }

  /// Gives lines without a page one, pages without a line one, and joins what both say.
  private mutating func fill(_ table: inout ImportedTable, of database: Int, with pages: [Int]) throws {
    for index in table.rows.indices where table.rows[index].node == nil {
      let node = ImportNode(id: moment.newID(), variant: .page, parent: database, name: table.rows[index].title, folder: nodes[database].folder)
      table.rows[index].node = try add(node)
    }
    let linked = Set(table.rows.compactMap(\.node))
    for node in pages where !linked.contains(node) && nodes[node].parent == database {
      table.rows.append(ImportedTable.Row(title: title(of: node), cells: Array(repeating: ImportedTable.empty, count: table.columns.count), node: node))
    }
    for index in table.rows.indices {
      guard let node = table.rows[index].node else { continue }
      nodes[node].row = index
      guard nodes[node].item == nil else { continue }
      if nodes[node].content.title == nil, !table.rows[index].title.isEmpty { nodes[node].content.title = table.rows[index].title }
      try table.fill(index, nodes[node].content.values)
    }
  }
}
