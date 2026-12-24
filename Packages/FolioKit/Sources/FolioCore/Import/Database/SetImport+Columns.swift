import Foundation

extension SetImport {
  /// Gives every database its columns, options and view, and every row its values.
  mutating func makeDatabases() throws {
    let databases = nodes.indices.filter { nodes[$0].variant == .database }
    var rowOf = [PageID: PageID]()
    var titled = [String: [(row: PageID, database: Int)]]()
    let ids = nodes.map(\.id)
    for database in databases {
      for node in nodes[database].table?.rows.compactMap(\.node) ?? [] {
        rowOf[nodes[node].id] = nodes[database].id
        // Two rows of one name say as well as thousands that it is not one row's alone.
        let known = titled[RowMatcher.exact(title(of: node)), default: []].suffix(2)
        if known.count < 2 || known.contains(where: { $0.database != database }) { titled[RowMatcher.exact(title(of: node)), default: []].append((nodes[node].id, database)) }
      }
    }
    for database in databases {
      try Task.checkCancellation()
      guard let table = nodes[database].table else { continue }
      let reader = columnReader(for: database, table, ids, rowOf, titled)
      if nodes[database].item != nil { makeRecordedColumns(of: database, table, reader) } else { makeColumns(of: database, table, reader) }
    }
    if isNotion { pairRelations(databases) }
  }

  private func columnReader(for database: Int, _ table: ImportedTable, _ ids: [PageID], _ rowOf: [PageID: PageID], _ titled: [String: [(row: PageID, database: Int)]])
    -> ColumnReader
  {
    // A file is named from where the table is or from where the row's page is.
    var folders = [(nodes[database].tables.first ?? nodes[database].file).map { set.files[$0].folder } ?? nodes[database].folder]
    folders += owners.filter { $0.value.contains(database) }.keys.sorted()
    // The reader keeps no hold of the nodes, which would be copied for each database.
    let found = { [index, folders] (address: String) -> LinkIndex.Target? in folders.lazy.compactMap { index(address, from: $0)?.target }.first }
    return ColumnReader(
      isNotion: isNotion, zone: moment.zone, dayOrder: options.dayOrder, prefersDecimalComma: table.prefersDecimalComma, asText: options.words.asText,
      database: { rowOf[$0] }, page: { address in if case .node(let node) = found(address) { ids[node] } else { nil } },
      file: { [shelf] address in if case .file(let file) = found(address) { shelf[file] } else { nil } },
      row: { title in
        let rows = titled[RowMatcher.exact(title)]?.filter { $0.database != database } ?? []
        return rows.count == 1 ? rows[0].row : nil
      })
  }

  private mutating func makeColumns(of database: Int, _ table: ImportedTable, _ reader: ColumnReader) {
    var maker = DatabaseMaker(nodes[database].id, moment, words: options.words)
    add(Array(table.columns.indices), of: table, to: &maker, reader, database)
    if let shown = table.shown {
      var columns = [ViewColumn(.title)]
      var seen = Set<Int>()
      for place in shown.compactMap(table.column(named:)) + Array(table.columns.indices) where seen.insert(place).inserted {
        columns += (maker.sources[place] ?? []).map { ViewColumn(.property($0), visible: seen.count <= shown.count) }
      }
      maker.columns = columns
    }
    if isNotion { notes.add(.viewsNotIncluded, path(of: database)) }
    nodes[database].database = maker.content
  }

  /// Reads columns of a table and puts their values into its rows.
  mutating func add(_ columns: [Int], of table: ImportedTable, to maker: inout DatabaseMaker, _ reader: ColumnReader, _ database: Int) {
    let file = path(of: database)
    for place in columns {
      let cells = table.rows.map { $0.cells[place] }
      let name = table.columns[place].name
      var kinds = [ImportWarning.Kind]()
      let read = reader.read(table.columns[place], cells, isList: table.lists.contains(place)) { kinds.append($0) }
      for kind in kinds { notes.add(kind, file, name) }
      for column in read {
        let property = maker.add(column, from: place)
        for (row, value) in maker.values(of: column, property) { if let node = table.rows[row].node { nodes[node].cells[property] = value } }
        for (row, time) in column.times {
          guard let node = table.rows[row].node else { continue }
          if column.type == .createdTime { nodes[node].content.createdAt = time } else { nodes[node].content.editedAt = time }
        }
      }
    }
  }

  /// An export writes both sides of a relation, each as a column of its own. One of them only shows what the other holds.
  private mutating func pairRelations(_ databases: [Int]) {
    struct Side {
      let database: Int
      let place: Int
      let id: PropertyID
      let related: PageID
      var links = Set<[PageID]>()
    }
    var sides = [Side]()
    for database in databases {
      let rows = nodes[database].table?.rows.compactMap(\.node) ?? []
      for (place, property) in (nodes[database].database?.properties ?? []).enumerated() where property.type == .relation {
        guard let related = property.config.relatedDatabase else { continue }
        var side = Side(database: database, place: place, id: property.id, related: related)
        for row in rows { if case .relation(let pages) = nodes[row].cells[property.id] { for page in pages { side.links.insert([nodes[row].id, page]) } } }
        sides.append(side)
      }
    }
    var paired = Set<PropertyID>()
    for (index, side) in sides.enumerated() where !paired.contains(side.id) && !side.links.isEmpty {
      let back = Set(side.links.map { [$0[1], $0[0]] })
      let other = sides[(index + 1)...].first {
        !paired.contains($0.id) && nodes[$0.database].id == side.related && $0.related == nodes[side.database].id && $0.links == back
      }
      guard let other else { continue }
      paired.formUnion([side.id, other.id])
      nodes[other.database].database?.properties[other.place].config.mirrors = side.id
      for row in nodes[other.database].table?.rows.compactMap(\.node) ?? [] { nodes[row].cells[other.id] = nil }
    }
  }
}

/// Makes the records of a database out of columns.
struct DatabaseMaker {
  let database: PageID
  private let moment: EditMoment
  private let words: ImportOptions.Words
  private(set) var properties = [PropertyRecord]()
  private var options: [PropertyID: [OptionRecord]] = [:]
  /// The properties each column of the table became.
  private(set) var sources: [Int: [PropertyID]] = [:]
  /// Every name in use, with the last number put after it.
  private var names: [String: Int] = [:]
  private var views = [ViewRecord]()
  private let isKnown: Bool
  /// What the first view lists; empty shows everything.
  var columns = [ViewColumn]()

  /// What the app's own record has of the database comes first.
  init(_ database: PageID, _ moment: EditMoment, words: ImportOptions.Words, _ known: DatabaseContent? = nil) {
    let content = known ?? DatabaseContent()
    isKnown = known != nil
    self.database = database
    self.moment = moment
    self.words = words
    properties = content.properties
    views = content.views
    options = Dictionary(grouping: content.options, by: \.property)
    names = Dictionary(properties.map { (OptionList.key($0.name), 1) }) { first, _ in first }
  }

  var content: DatabaseContent {
    let views = views.isEmpty && !isKnown ? [ViewRecord(id: moment.newID(), database: database, name: words.view, layout: .table, columns: columns, rank: .first)] : views
    return DatabaseContent(properties: properties, options: properties.flatMap { options[$0.id] ?? [] }, views: views)
  }

  mutating func add(_ column: ReadColumn, from place: Int? = nil) -> PropertyID {
    let id: PropertyID = moment.newID()
    let name = OptionList.clean(column.name)
    let free = freeName(name.isEmpty ? "\(words.column) \(properties.count + 1)" : name)
    properties.append(
      PropertyRecord(id: id, database: database, name: free, type: column.type, config: column.config, rank: Rank.between(properties.last?.rank, nil) ?? .first))
    if let place { sources[place, default: []].append(id) }
    addOptions(column.options, to: id, isStatus: column.type == .status)
    return id
  }

  private mutating func freeName(_ name: String) -> String {
    let key = OptionList.key(name)
    guard var number = names[key] else {
      names[key] = 1
      return name
    }
    repeat { number += 1 } while names[OptionList.key("\(name) \(number)")] != nil
    names[key] = number
    names[OptionList.key("\(name) \(number)")] = 1
    return "\(name) \(number)"
  }

  /// Makes the options a property lacks.
  mutating func addOptions(_ found: [HTMLCell.Option], to property: PropertyID, isStatus: Bool) {
    var known = options[property] ?? []
    var keys = Set(known.map { OptionList.key($0.name) })
    for option in found {
      let name = OptionList.clean(option.name)
      guard !name.isEmpty, keys.insert(OptionList.key(name)).inserted else { continue }
      known.append(
        OptionRecord(
          id: moment.newID(), property: property, name: name, color: option.color ?? FolioColor.allCases[known.count % FolioColor.allCases.count],
          group: isStatus ? Self.group(of: name) : nil, rank: Rank.between(known.last?.rank, nil) ?? .first))
    }
    options[property] = known
  }

  /// The options every status starts with in the export; nothing in it says which part of the work any other belongs to.
  private static func group(of name: String) -> StatusGroup {
    switch name.lowercased() {
    case "in progress": .active
    case "done", "complete", "completed": .done
    default: .todo
    }
  }

  /// The values of a column with options named by id.
  func values(of column: ReadColumn, _ property: PropertyID) -> [(row: Int, value: CellValue)] {
    let ids = Dictionary((options[property] ?? []).map { (OptionList.key($0.name), $0.id) }) { first, _ in first }
    return column.values.compactMap { row, value in
      switch value {
      case .value(let value): return (row, value)
      case .options(let names):
        var seen = Set<OptionID>()
        let chosen = names.compactMap { ids[OptionList.key($0)] }.filter { seen.insert($0).inserted }
        guard let first = chosen.first else { return nil }
        return (row, column.type == .multiSelect ? .options(chosen) : .option(first))
      }
    }
  }

  mutating func change(_ property: PropertyID, _ change: (inout PropertyRecord) -> Void) {
    if let index = properties.firstIndex(where: { $0.id == property }) { change(&properties[index]) }
  }
}
