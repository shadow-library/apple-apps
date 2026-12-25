import GRDB
import ShadowCore
import ShadowStore

/// Deletes pages for good, a bounded number of records in each write. What is innermost goes first and the page itself last, so that a deletion the app is closed
/// in the middle of leaves the page in the trash, to be deleted again, and never leaves pages without the ones they were in.
struct PagePurge {
  static let recordsPerWrite = 1000
  static let pagesPerWrite = 200

  static let ownedKinds: [FolioKind] = [.block, .cell, .pageTag, .version, .conflict, .view, .template]

  let root: PageID
  /// Everything inside the page, innermost first, the page last.
  let pages: [PageID]

  init(_ root: PageID, in reads: IndexReads) throws(FolioError) {
    self.root = root
    let owners = try reads.pagesInside([root])
    let inside = Dictionary(grouping: owners.filter { $0.container.parent != nil }, by: \.container.parent)
    var layers = [root]
    var seen: Set<PageID> = [root]
    var next = 0
    while next < layers.count {
      for page in inside[layers[next]] ?? [] where seen.insert(page.id).inserted { layers.append(page.id) }
      next += 1
    }
    // What is left belongs to the templates of a database inside, which no list shows, so that its order does not matter.
    pages = owners.map(\.id).filter { !seen.contains($0) } + layers.reversed()
  }

  /// Deletes what the pages own, then the pages, and returns how many records and pages went and whether the batch is through. Nil when the root has left the trash meanwhile.
  func step(_ batch: ArraySlice<PageID>, in transaction: inout WriteTransaction) throws(FolioError) -> (records: Int, pages: Int, isDone: Bool)? {
    let reads = IndexReads(transaction)
    guard try PageAncestry(of: [root], in: reads).standing(of: root).isTrashed else { return nil }
    let kept = try pagesMovedAway(among: batch, in: reads)
    let batch = batch.filter { !kept.contains($0) }
    let owned = try reads.recordsOwned(by: batch, Self.ownedKinds, limit: Self.recordsPerWrite)
    let isDone = owned.count < Self.recordsPerWrite
    let present = isDone ? try reads.stubs(of: batch) : []
    // A template goes after the page that is its content, as everything does after what is in it.
    let templates = present.reduce(into: [PageID: EntityRef]()) { templates, page in
      if case .template(let id) = page.container, owned.contains(id.ref) { templates[page.id] = id.ref }
    }
    for ref in owned where !templates.values.contains(ref) { try PageRecord.purge(ref, in: &transaction) }
    guard isDone else { return (owned.count, 0, false) }
    for page in batch where present.contains(where: { $0.id == page }) {
      try PageRecord.purge(page.ref, in: &transaction)
      if let template = templates[page] { try PageRecord.purge(template, in: &transaction) }
    }
    try RecentTable.forget(batch, in: reads)
    try RecoveredTable.forget(batch, in: reads)
    try reads.run { database in for page in batch { try FoldStore.forget(page, in: database) } }
    return (owned.count + present.count, present.count, true)
  }

  /// Pages that were taken out of the root since the list was made.
  private func pagesMovedAway(among batch: ArraySlice<PageID>, in reads: IndexReads) throws(FolioError) -> Set<PageID> {
    let ancestry = try PageAncestry(of: batch, in: reads)
    return Set(
      batch.filter { id in
        if case .template = ancestry.standing(of: id) { return false }
        return id != root && ancestry.stubs[id] != nil && !ancestry.isInside(id, root) && !ancestry.isInside(root, id)
      })
  }
}

extension IndexReads {
  /// Those of the pages that are there and every page inside them: subpages, rows and the content of a database's templates, also what is in the trash.
  public func everyPage(inside pages: [PageID]) throws(FolioError) -> Set<PageID> { Set(try pagesInside(pages).map(\.id)) }

  /// The pages, everything inside them, and the content of templates that belong to a database among them.
  func pagesInside(_ pages: [PageID]) throws(FolioError) -> [(id: PageID, container: PageContainer)] {
    let templates = IndexTable.name(of: .template)
    return try run { database in
      let rows = try Row.fetchCursor(
        database,
        sql: """
          WITH RECURSIVE inside (key) AS (
            SELECT value FROM json_each(?)
            UNION SELECT page.key FROM inside JOIN \(Self.pageTable) AS page ON page.owner IN ('page:' || inside.key, 'database:' || inside.key)
            UNION SELECT page.key FROM inside JOIN \(templates) AS template ON template.owner = inside.key JOIN \(Self.pageTable) AS page ON page.owner = 'template:' || template.key
            UNION SELECT page.key FROM inside JOIN \(RemovedTable.name) AS removed ON removed.owner = inside.key AND removed.kind = ?
              JOIN \(Self.pageTable) AS page ON page.owner = 'template:' || removed.key
          )
          SELECT page.key, page.owner FROM inside JOIN \(Self.pageTable) AS page ON page.key = inside.key ORDER BY page.key
          """, arguments: [KeyList.text(pages), FolioKind.template.rawValue])
      var found = [(id: PageID, container: PageContainer)]()
      while let row = try rows.next() { if let id = PageID(row[0] as String), let container = PageContainer(indexed: row[1]) { found.append((id, container)) } }
      return found
    }
  }

  /// Records that hang from the pages, removed ones too. A property comes after its choices, since those are found through it.
  func recordsOwned(by pages: [PageID], _ kinds: [FolioKind], limit: Int) throws(FolioError) -> [EntityRef] {
    let owners = KeyList.text(pages)
    let columns =
      "SELECT key FROM \(IndexTable.name(of: .property)) WHERE owner IN (SELECT value FROM json_each(?1)) UNION "
      + "SELECT key FROM \(RemovedTable.name) WHERE kind = '\(FolioKind.property.rawValue)' AND owner IN (SELECT value FROM json_each(?1))"
    return try run { database in
      var refs = [EntityRef]()
      func add(_ kind: FolioKind, ownedBy owners: String, _ arguments: StatementArguments) throws {
        for (table, clause) in [(IndexTable.name(of: kind), ""), (RemovedTable.name, "kind = '\(kind.rawValue)' AND ")] where refs.count < limit {
          let keys = try String.fetchAll(
            database, sql: "SELECT key FROM \(table) WHERE \(clause)owner IN (\(owners)) LIMIT \(limit - refs.count)", arguments: arguments)
          refs += keys.compactMap { EntityKey($0) }.map { EntityRef(kind: kind.entityKind, key: $0) }
        }
      }
      try add(.option, ownedBy: columns, [owners])
      for kind in kinds + [.property] { try add(kind, ownedBy: "SELECT value FROM json_each(?1)", [owners]) }
      return refs
    }
  }
}
