import Foundation
import GRDB
import ShadowCore

/// Works out the values one read asks for. It first follows properties, without rows, to the columns of every database they are made of; then loads those with a
/// query for each table; and only then works anything out, so no value costs a query of its own. Used within one transaction and by one caller at a time.
final class DatabaseEngine {
  enum Rows {
    case all
    /// Trashed ones are loaded only for the row a screen shows itself.
    case some(Set<PageID>, includingTrashed: Bool = false)
  }

  /// Above this many rows asked for by id, or after this many rounds of following relations, a related database is loaded whole.
  private static let largestSelection = 300
  private static let maximumRounds = 6

  let reads: IndexReads
  let context: DatabaseContext
  private(set) var sheets: [DatabaseSheet] = []
  private var numbers: [PageID: Int] = [:]
  private var pending: [(sheet: Int, slot: Int, field: FieldKey)] = []
  private(set) var labels: [PageID: PageLabel] = [:]
  private(set) var tags: [TagID: TagRecord] = [:]
  private(set) lazy var names = ValueNames(options: optionNames, pages: labels.mapValues(\.title), tags: tags.mapValues(\.name))

  init(_ database: PageID, reads: IndexReads, context: DatabaseContext) throws(FolioError) {
    self.reads = reads
    self.context = context
    _ = try number(of: database)
  }

  /// The database the read is about.
  var root: DatabaseSheet { sheets[0] }

  /// Loads all that `fields` of the root's rows are made of. `pages` are shown by name beside what the rows name.
  func load(_ fields: Set<FieldKey>, of rows: Rows, naming pages: Set<PageID> = []) throws(FolioError) {
    for field in fields.sorted(by: { $0.text < $1.text }) { need(field, in: 0) }
    while let next = pending.popLast() { sheets[next.sheet].sources[next.slot] = try source(of: next.field, in: next.sheet) }
    try loadRows(rows, of: 0)
    try followRelations()
    try nameEverything(pages)
  }

  func value(_ field: FieldKey, of row: Int) -> ComputedValue { root.slots[field].flatMap { root.values[$0][row] } ?? .empty }

  func values(_ field: FieldKey, of rows: [Int]) -> [ComputedValue] {
    guard let slot = root.slots[field] else { return rows.map { _ in .empty } }
    if root.sources[slot].isWorkedOut { settle(rows.map { Node(sheet: 0, slot: slot, row: $0) }) }
    let column = root.values[slot]
    return rows.map { column[$0] ?? .empty }
  }

  private var optionNames: [OptionID: (name: String, position: Int)] {
    sheets.reduce(into: [:]) { names, sheet in names.merge(sheet.shape.optionNames) { first, _ in first } }
  }
}

// Following properties to their columns.
extension DatabaseEngine {
  private func number(of database: PageID) throws(FolioError) -> Int {
    if let number = numbers[database] { return number }
    sheets.append(DatabaseSheet(try reads.shape(of: database)))
    numbers[database] = sheets.count - 1
    return sheets.count - 1
  }

  @discardableResult
  private func need(_ field: FieldKey, in sheet: Int) -> Int {
    let (slot, isNew) = sheets[sheet].slot(of: field)
    if isNew { pending.append((sheet, slot, field)) }
    return slot
  }

  private func source(of field: FieldKey, in sheet: Int) throws(FolioError) -> DatabaseSheet.Source {
    switch field {
    case .title: return .title
    case .created: return .created
    case .edited: return .edited
    case .tags: return .tags
    case .unknown: return .fixed(.unsupported)
    case .property(let id):
      guard let property = sheets[sheet].shape[id] else { return .fixed(.absentProperty) }
      switch property.type.known {
      case .createdTime: return .created
      case .editedTime: return .edited
      case .relation: return try reads.nearSide(of: property).map { .farSide(near: $0) } ?? .cells(property)
      case .rollup: return try rollup(property, in: sheet)
      case .formula: return formula(property, in: sheet)
      default: return .cells(property)
      }
    }
  }

  private func formula(_ property: PropertyRecord, in sheet: Int) -> DatabaseSheet.Source {
    let source = property.config.formula
    guard !source.isEmpty else { return .fixed(.empty) }
    guard let compile = context.formulas else { return .fixed(.formulasUnavailable) }
    let compiled = compile(source)
    return .formula(compiled, reads: compiled.references.map { ($0, need($0, in: sheet)) })
  }

  private func rollup(_ property: PropertyRecord, in sheet: Int) throws(FolioError) -> DatabaseSheet.Source {
    let config = property.config
    guard let relation = config.rollupRelation else { return .fixed(.empty) }
    guard let link = sheets[sheet].shape[relation], link.type == .relation, let database = link.config.relatedDatabase else { return .fixed(.brokenRollup) }
    guard !config.holdsUnknownRollup else { return .fixed(.unsupported) }
    let related = try number(of: database)
    let field = config.rollupField ?? .title
    if case .property(let id) = field, sheets[related].shape[id] == nil { return .fixed(.brokenRollup) }
    return .rollup(relation: need(.property(relation), in: sheet), sheet: related, field: need(field, in: related), config.rollupFunction)
  }
}

// Loading.
extension DatabaseEngine {
  private func loadRows(_ selection: Rows, of number: Int) throws(FolioError) {
    let sheet = sheets[number]
    let owner = ContainerKey.text(.database(sheet.shape.id))
    let scope: (sql: String, arguments: StatementArguments)
    switch selection {
    case .all:
      sheet.removeRows()
      sheet.isComplete = true
      scope = ("p.owner = ?", [owner])
    case .some(let ids, let trashed):
      let missing = ids.subtracting(sheet.asked)
      sheet.asked.formUnion(missing)
      guard !missing.isEmpty else { return }
      if trashed { sheet.trashed.formUnion(missing) }
      scope = ("p.owner = ? AND p.key IN (SELECT value FROM json_each(?))", [owner, IndexReads.list(missing.map(\.text))])
    }
    let first = sheet.rows.count
    let (rows, keys) = try rows(scope, from: first, trashed: sheet.trashed)
    sheet.append(rows)
    for (slot, source) in sheet.sources.enumerated() {
      switch source {
      case .title: sheet.values[slot] += rows.map { .words($0.title) }
      case .created: sheet.values[slot] += rows.map { .date(context.date(ofMillis: $0.createdAt)) }
      case .edited: sheet.values[slot] += rows.map { .date(context.date(ofMillis: $0.editedAt)) }
      case .fixed(let value): sheet.values[slot] += Array(repeating: value, count: rows.count)
      case .formula, .rollup: sheet.values[slot] += Array(repeating: nil, count: rows.count)
      case .tags: sheet.values[slot] += try tags(scope, of: rows.count, at: keys, from: first)
      case .farSide(let near): sheet.values[slot] += try farSide(near, scope, of: rows.count, at: keys, from: first)
      case .cells: break
      }
    }
    try loadCells(scope, into: sheet, at: keys, from: first, count: rows.count)
  }

  private typealias Scope = (sql: String, arguments: StatementArguments)

  private func rows(_ scope: Scope, from first: Int, trashed wanted: Set<PageID>) throws(FolioError) -> (rows: [SheetRow], keys: [String: Int]) {
    let sql = """
      SELECT p.key, json_extract(p.members, '$.title'), json_extract(p.members, '$.icon'), json_extract(p.members, '$.cover'), json_extract(p.members, '$.created_at'),
        json_extract(p.members, '$.edited_at'), json_extract(p.members, '$.trashed') FROM \(IndexTable.name(of: .page)) p WHERE \(scope.sql) ORDER BY p.parent, p.rank, p.key
      """
    return try reads.run { database in
      var rows = [SheetRow]()
      var keys = [String: Int]()
      let found = try Row.fetchCursor(database, sql: sql, arguments: scope.arguments)
      while let row = try found.next() {
        let key: String = row[0]
        let trashed: Int64? = row[6]
        guard let id = PageID(key), trashed == nil || wanted.contains(id) else { continue }
        let title: String? = row[1]
        let created: Int64 = row[4]
        keys[key] = first + rows.count
        rows.append(
          SheetRow(
            id: id, title: title ?? "", icon: IndexReads.value(PageIcon.self, row[2]), cover: IndexReads.value(PageCover.self, row[3]), createdAt: created,
            editedAt: row[5] ?? created, isTrashed: trashed != nil))
      }
      return (rows, keys)
    }
  }

  /// Every stored column of the rows, in one query.
  private func loadCells(_ scope: Scope, into sheet: DatabaseSheet, at keys: [String: Int], from first: Int, count: Int) throws(FolioError) {
    var columns = [CellColumn]()
    var slots = [Int]()
    var positions = [String: Int]()
    for (slot, source) in sheet.sources.enumerated() {
      guard case .cells(let property) = source else { continue }
      positions[property.id.text] = columns.count
      columns.append(CellColumn(property, options: sheet.shape.options(of: property.id)))
      slots.append(slot)
    }
    guard !columns.isEmpty else { return }
    var loaded = columns.map { [ComputedValue](repeating: $0.absent, count: count) }
    let sql = """
      SELECT c.owner, c.parent, \(CellColumn.selection), c.members FROM \(IndexTable.name(of: .page)) p CROSS JOIN \(IndexTable.name(of: .cell)) c ON c.owner = p.key,
        json_each(c.members, '$.value') e WHERE \(scope.sql) AND c.parent IN (SELECT value FROM json_each(?))
      """
    try reads.run { database in
      let cells = try Row.fetchCursor(database, sql: sql, arguments: scope.arguments + [IndexReads.list(positions.keys)])
      var last: (owner: String, row: Int?) = ("", nil)
      var before: (row: Int, column: Int)?
      while let cell = try cells.next() {
        let owner: String = cell[0]
        if owner != last.owner { last = (owner, keys[owner]) }
        guard let row = last.row, let column = positions[cell[1] as String] else { continue }
        // A value is one member; two are the work of a newer build.
        let isSplit = before.map { $0 == (row, column) } ?? false
        loaded[column][row - first] = isSplit ? .unsupported : columns[column].value(kind: cell[2], text: cell[3]) { cell[4] }
        before = (row, column)
      }
    }
    for (column, slot) in slots.enumerated() { sheet.values[slot] += loaded[column] }
  }

  private func tags(_ scope: Scope, of count: Int, at keys: [String: Int], from first: Int) throws(FolioError) -> [ComputedValue?] {
    if tags.isEmpty { tags = Dictionary(try reads.tags().map { ($0.id, $0) }) { first, _ in first } }
    var found = [[TagID]](repeating: [], count: count)
    let sql = """
      SELECT t.owner, t.parent FROM \(IndexTable.name(of: .page)) p CROSS JOIN \(IndexTable.name(of: .pageTag)) t ON t.owner = p.key WHERE \(scope.sql)
      """
    try reads.run { database in
      let rows = try Row.fetchCursor(database, sql: sql, arguments: scope.arguments)
      while let row = try rows.next() {
        guard let index = keys[row[0] as String], let tag = TagID(row[1] as String), tags[tag] != nil else { continue }
        found[index - first].append(tag)
      }
    }
    let names = tags.mapValues { TextFolding.caseFolded($0.name) }
    return found.map { ids in ids.isEmpty ? .empty : .tags(ids.sorted { (names[$0] ?? "", $0) < (names[$1] ?? "", $1) }) }
  }

  private func farSide(_ near: PropertyRecord, _ scope: Scope, of count: Int, at keys: [String: Int], from first: Int) throws(FolioError) -> [ComputedValue?] {
    var found = [[PageID]](repeating: [], count: count)
    if near.database != root.shape.id, try reads.isTrashed(near.database) { return Array(repeating: .empty, count: count) }
    let sql = """
      SELECT p.key, c.owner FROM \(IndexTable.name(of: .page)) p CROSS JOIN \(LinkTable.name) l ON l.target = p.key CROSS JOIN \(IndexTable.name(of: .cell)) c ON c.key = l.source
        CROSS JOIN \(IndexTable.name(of: .page)) n ON n.key = c.owner WHERE \(scope.sql) AND l.kind = ? AND c.parent = ? AND n.owner = ?
        AND json_extract(n.members, '$.trashed') IS NULL ORDER BY n.rank, n.key
      """
    let arguments = scope.arguments + [LinkKind.relation.rawValue, near.id.text, ContainerKey.text(.database(near.database))]
    try reads.run { database in
      let rows = try Row.fetchCursor(database, sql: sql, arguments: arguments)
      while let row = try rows.next() { if let index = keys[row[0] as String], let page = PageID(row[1] as String) { found[index - first].append(page) } }
    }
    return found.map { $0.isEmpty ? .empty : .pages($0) }
  }

  /// Loads the related rows rollups look at, round by round, since a related row can have rollups of its own.
  private func followRelations() throws(FolioError) {
    var followed = [Int](repeating: 0, count: sheets.count)
    var round = 0
    while true {
      var wanted = [Int: Set<PageID>]()
      for (number, sheet) in sheets.enumerated() {
        let fresh = followed[number]..<sheet.rows.count
        followed[number] = sheet.rows.count
        for case .rollup(let relation, let related, _, _) in sheet.sources where !sheets[related].isComplete {
          for case .pages(let pages) in sheet.values[relation][fresh] {
            for page in pages where !sheets[related].asked.contains(page) { wanted[related, default: []].insert(page) }
          }
        }
      }
      guard !wanted.isEmpty else { return }
      for (number, ids) in wanted.sorted(by: { $0.key < $1.key }) {
        let isLarge = round >= Self.maximumRounds || sheets[number].asked.count + ids.count > Self.largestSelection
        if isLarge { followed[number] = 0 }
        try loadRows(isLarge ? .all : .some(ids), of: number)
      }
      round += 1
    }
  }

  /// Finds the titles of every page a loaded value names, and takes away the links to pages that are gone, in the trash or not in the related database any more.
  private func nameEverything(_ pages: Set<PageID>) throws(FolioError) {
    var named = pages
    for sheet in sheets { for slot in sheet.sources.indices { for case .pages(let ids) in relationValues(of: sheet, at: slot) { named.formUnion(ids) } } }
    let found = try reads.labels(of: named, in: root.shape.id)
    labels = found.mapValues(\.label)
    for sheet in sheets {
      for (slot, source) in sheet.sources.enumerated() {
        guard case .cells(let property) = source, !relationValues(of: sheet, at: slot).isEmpty else { continue }
        let container = property.config.relatedDatabase.map { ContainerKey.text(.database($0)) }
        for row in sheet.rows.indices {
          guard case .pages(let ids) = sheet.values[slot][row] else { continue }
          if property.type == .relation {
            let live = ids.filter { id in found[id].map { container == nil || $0.container == container } ?? false }
            sheet.values[slot][row] = live.isEmpty ? .empty : .pages(live)
          } else {
            sheet.values[slot][row] = .words(ids.compactMap { found[$0]?.label.title }.joined(separator: ", "))
          }
        }
      }
    }
  }

  private func relationValues(of sheet: DatabaseSheet, at slot: Int) -> [ComputedValue?] {
    switch sheet.sources[slot] {
    case .farSide: sheet.values[slot]
    case .cells(let property) where property.type == .relation || property.type == .text: sheet.values[slot]
    default: []
    }
  }
}

// Working out formulas and rollups.
extension DatabaseEngine {
  private struct Node: Hashable {
    let sheet: Int
    let slot: Int
    let row: Int
  }

  private struct Visit {
    let node: Node
    let needs: [Node]
    var next = 0
    let number: Int
    var lowest: Int
    var readsItself = false
  }

  private func isSettled(_ node: Node) -> Bool { sheets[node.sheet].values[node.slot][node.row] != nil }

  /// Works values out after everything they read. Values that read one another, over any number of rows and databases, are one strongly connected component and
  /// all become an error, whichever of them is asked for first. Nothing here recurses, so a chain can be as long as a database.
  private func settle(_ asked: [Node]) {
    var visits = [Visit]()
    var open = [Node]()
    var numbers = [Node: Int]()
    var count = 0
    func visit(_ node: Node) {
      visits.append(Visit(node: node, needs: needs(of: node), number: count, lowest: count))
      numbers[node] = count
      open.append(node)
      count += 1
    }
    for start in asked where !isSettled(start) {
      guard !needs(of: start).allSatisfy(isSettled) else {
        sheets[start.sheet].values[start.slot][start.row] = result(of: start)
        continue
      }
      visit(start)
      while var top = visits.popLast() {
        if top.next < top.needs.count {
          let need = top.needs[top.next]
          top.next += 1
          let isOpen = !isSettled(need)
          if isOpen, let number = numbers[need] {
            top.lowest = min(top.lowest, number)
            if need == top.node { top.readsItself = true }
          }
          visits.append(top)
          if isOpen, numbers[need] == nil { visit(need) }
          continue
        }
        if top.lowest == top.number {
          let members = open[(open.lastIndex(of: top.node) ?? open.count)...]
          let isLoop = members.count > 1 || top.readsItself
          for member in members {
            sheets[member.sheet].values[member.slot][member.row] = isLoop ? .loop : result(of: member)
            numbers[member] = nil
          }
          open.removeLast(members.count)
        }
        if let parent = visits.indices.last { visits[parent].lowest = min(visits[parent].lowest, top.lowest) }
      }
    }
  }

  private func needs(of node: Node) -> [Node] {
    let sheet = sheets[node.sheet]
    switch sheet.sources[node.slot] {
    case .formula(_, let reads):
      return reads.compactMap { sheet.sources[$0.slot].isWorkedOut ? Node(sheet: node.sheet, slot: $0.slot, row: node.row) : nil }
    case .rollup(let relation, let related, let field, _):
      guard sheets[related].sources[field].isWorkedOut else { return [] }
      return targets(of: node.row, in: sheet, relation: relation, related: related).map { Node(sheet: related, slot: field, row: $0) }
    default: return []
    }
  }

  private func targets(of row: Int, in sheet: DatabaseSheet, relation: Int, related: Int) -> [Int] {
    guard case .pages(let pages) = sheet.values[relation][row] else { return [] }
    return pages.compactMap { sheets[related].index[$0] }
  }

  private func result(of node: Node) -> ComputedValue {
    let sheet = sheets[node.sheet]
    switch sheet.sources[node.slot] {
    case .formula(let formula, let reads):
      let read = Dictionary(uniqueKeysWithValues: reads.map { ($0.field, sheet.values[$0.slot][node.row] ?? .empty) })
      let names = names
      return formula.value(
        for: FormulaRow(
          today: context.today, minute: context.minute, value: { read[$0] ?? .absentProperty }, optionName: { names.option($0) }, pageTitle: { names.page($0) },
          tagName: { names.tag($0) }))
    case .rollup(let relation, let related, let field, let function):
      let column = sheets[related].values[field]
      return function.result(over: targets(of: node.row, in: sheet, relation: relation, related: related).map { column[$0] ?? .empty })
    default: return .empty
    }
  }
}
