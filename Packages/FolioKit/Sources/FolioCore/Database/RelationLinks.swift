import GRDB

extension IndexReads {
  /// Every row in the owner's order, those in the trash included, since they keep their places.
  func ranks(ofRowsIn database: PageID) throws(FolioError) -> [(id: PageID, rank: Rank)] {
    try run { connection in
      let sql = "SELECT key, rank FROM \(IndexTable.name(of: .page)) WHERE owner = ? ORDER BY parent, rank, key"
      let rows = try Row.fetchCursor(connection, sql: sql, arguments: [ContainerKey.text(.database(database))])
      var ranks = [(id: PageID, rank: Rank)]()
      while let row = try rows.next() { if let id = PageID(row[0] as String), let rank = Rank(row[1]) { ranks.append((id, rank)) } }
      return ranks
    }
  }

  /// The rows whose cell of this property names a page, those out of sight included. A template and a page that was a row once keep their cells and are none.
  func rows(linking target: PageID, through near: PropertyRecord) throws(FolioError) -> [PageID] {
    let sql = """
      SELECT c.owner FROM \(LinkTable.name) l JOIN \(IndexTable.name(of: .cell)) c ON c.key = l.source JOIN \(IndexTable.name(of: .page)) p ON p.key = c.owner
      WHERE l.target = ? AND l.kind = ? AND c.parent = ? AND p.owner = ? ORDER BY c.owner
      """
    let arguments: StatementArguments = [target.text, LinkKind.relation.rawValue, near.id.text, ContainerKey.text(.database(near.database))]
    return try run { database in try String.fetchAll(database, sql: sql, arguments: arguments) }.compactMap { PageID($0) }
  }

  /// The links a property holds as its far side shows them: by the row they lead to, in the order of the rows that hold them.
  func links(from near: PropertyRecord) throws(FolioError) -> [PageID: [PageID]] {
    var links = [PageID: [PageID]]()
    guard let related = near.config.relatedDatabase else { return links }
    let rows = Set(try ranks(ofRowsIn: related).map(\.id))
    let cells = Dictionary(try cells(of: near).map { ($0.row, $0.value) }) { first, _ in first }
    for row in try ranks(ofRowsIn: near.database) {
      guard case .relation(let targets) = cells[row.id] else { continue }
      for target in targets where rows.contains(target) { links[target, default: []].append(row.id) }
    }
    return links
  }

  /// The two-way relations of a row whose other side takes one link only, so that a copy of the row cannot have the link as well.
  ///
  /// The links a row shows from the far side are not copied at all. They are in the cells of other rows, and a cell is one value: writing it again for a copy would
  /// put back what another device changed there meanwhile.
  func relationsKeptByOneRow(of container: PageContainer) throws(FolioError) -> [PropertyRecord] {
    guard case .database(let database) = container else { return [] }
    var kept = [PropertyRecord]()
    for property in try properties(of: database) where property.type == .relation {
      if try nearSide(of: property) == nil, try farSides(of: property).contains(where: \.config.limitsToOne) { kept.append(property) }
    }
    return kept
  }

  /// Gives the databases of a copy the links they show from the far side of a two-way relation whose near side is not copied with them.
  func keepingLinks(in bundle: ContentBundle) throws(FolioError) -> ContentBundle {
    var kept = bundle
    let copied = Set(bundle.pages.values.flatMap { $0.database?.properties.map(\.id) ?? [] })
    for (id, content) in bundle.pages {
      for (index, property) in (content.database?.properties ?? []).enumerated() {
        guard let near = try nearSide(of: property), !copied.contains(near.id) else { continue }
        let links = try links(from: near)
        kept.pages[id]?.database?.properties[index].config.mirrors = nil
        for row in bundle.rows(of: id) { kept.pages[row.page.id]?.cells[property.id] = links[row.page.id].map { .relation($0) } }
      }
    }
    return kept
  }
}
