import Foundation
import GRDB
import ShadowCore
import ShadowStore

/// Reads of the index inside one transaction. In a write the index is as it was when the write began: it does not show the body's own changes.
public struct IndexReads {
  public let database: Database

  public init(_ transaction: ReadTransaction) {
    database = transaction.database
  }

  public init(_ transaction: borrowing WriteTransaction) {
    database = transaction.database
  }

  // The generic queries every read below is made of.

  func record<Record: IndexedRecord>(_: Record.Type, _ ref: EntityRef) throws(FolioError) -> Record? {
    try fetch(Record.self, "WHERE key = ?", [ref.key.rawValue]).first
  }

  /// Every record under an owner, in list order.
  func records<Record: IndexedRecord>(_: Record.Type, owner: String) throws(FolioError) -> [Record] {
    try fetch(Record.self, "WHERE owner = ? ORDER BY parent, rank, key", [owner])
  }

  func records<Record: IndexedRecord>(_: Record.Type, parent: String) throws(FolioError) -> [Record] {
    try fetch(Record.self, "WHERE parent = ? ORDER BY owner, rank, key", [parent])
  }

  func all<Record: IndexedRecord>(_: Record.Type) throws(FolioError) -> [Record] { try fetch(Record.self, "ORDER BY owner, parent, rank, key") }

  /// `clause` follows `SELECT … FROM <table>` and may use `json_extract(members, …)`; values go in `arguments`, never in the text.
  func fetch<Record: IndexedRecord>(_: Record.Type, _ clause: String, _ arguments: StatementArguments = []) throws(FolioError) -> [Record] {
    try run { database in
      let rows = try Row.fetchCursor(database, sql: "SELECT key, members FROM \(IndexTable.name(of: Record.kind)) \(clause)", arguments: arguments)
      var records = [Record]()
      while let row = try rows.next() { if let record = Self.decode(Record.self, key: row["key"], members: row["members"]) { records.append(record) } }
      return records
    }
  }

  func run<Value>(_ body: (Database) throws -> Value) throws(FolioError) -> Value {
    do {
      return try body(database)
    } catch {
      throw .wrapping(error)
    }
  }

  static func decode<Record: IndexedRecord>(_: Record.Type, key: String, members: String) -> Record? {
    guard let key = EntityKey(key), let object = (try? CanonicalJSON.decode(Data(members.utf8), mode: .lenient))?.objectValue else { return nil }
    let reader = FolioMemberReader<Record.Field>(Dictionary(uniqueKeysWithValues: object.map { (ExactString($0.key), $0.value) }))
    return try? Record(ref: EntityRef(kind: Record.kind.entityKind, key: key), reading: reader)
  }
}

extension IndexReads {
  public func page(_ id: PageID) throws(FolioError) -> PageRecord? { try record(PageRecord.self, id.ref) }

  /// The pages in a container, trashed ones included, in the owner's order.
  public func pages(in container: PageContainer) throws(FolioError) -> [PageRecord] { try records(PageRecord.self, owner: ContainerKey.text(container)) }

  /// The pages a page is inside, outermost first, without the page. Stops where a loop begins, which two moves on two devices can make.
  public func ancestors(of id: PageID) throws(FolioError) -> [PageRecord] {
    var path = [PageRecord]()
    var seen: Set<PageID> = [id]
    var next = try page(id)?.place.container.parent
    while let current = next, seen.insert(current).inserted, let page = try page(current) {
      path.insert(page, at: 0)
      next = page.place.container.parent
    }
    return path
  }

  /// Whether the page and everything it is inside are out of the trash and part of the workspace rather than of a template.
  public func isLive(_ id: PageID) throws(FolioError) -> Bool {
    guard let page = try page(id) else { return false }
    let path = try ancestors(of: id) + [page]
    guard path.allSatisfy({ $0.trashedAt == nil }) else { return false }
    if case .template = path[0].place.container { return false }
    return true
  }

  public func blocks(of page: PageID) throws(FolioError) -> BlockTree { BlockTree(records: try records(BlockRecord.self, owner: page.text), of: page) }

  public func properties(of database: PageID) throws(FolioError) -> [PropertyRecord] { try records(PropertyRecord.self, owner: database.text) }
  public func property(_ id: PropertyID) throws(FolioError) -> PropertyRecord? { try record(PropertyRecord.self, id.ref) }
  public func options(of property: PropertyID) throws(FolioError) -> [OptionRecord] { try records(OptionRecord.self, owner: property.text) }
  public func views(of database: PageID) throws(FolioError) -> [ViewRecord] { try records(ViewRecord.self, owner: database.text) }
  public func view(_ id: ViewID) throws(FolioError) -> ViewRecord? { try record(ViewRecord.self, id.ref) }

  /// The page that was made anew of one another device deleted for good without having seen what was done to it (`PageRecovery`).
  public func successor(of page: PageID) throws(FolioError) -> PageID? {
    let new = try run { database in try PageRecovery.reborn(page.ref, in: ReadTransaction(database: database, registry: FolioSchema.registry)) }
    return try new.flatMap { id throws(FolioError) in try self.page(PageID(id))?.id }
  }

  /// A row's cells, emptied ones left out.
  public func cells(of row: PageID) throws(FolioError) -> [PropertyID: CellValue] {
    Dictionary(try records(CellRecord.self, owner: row.text).compactMap { cell in cell.value.map { (cell.property, $0) } }) { first, _ in first }
  }

  /// The cells of every row of a database, in one query.
  public func cells(ofRowsIn database: PageID) throws(FolioError) -> [PageID: [PropertyID: CellValue]] {
    let rows = IndexTable.name(of: .page)
    let cells = try fetch(CellRecord.self, "WHERE owner IN (SELECT key FROM \(rows) WHERE owner = ?)", [ContainerKey.text(.database(database))])
    return cells.reduce(into: [:]) { result, cell in if let value = cell.value { result[cell.row, default: [:]][cell.property] = value } }
  }

  public func tags() throws(FolioError) -> [TagRecord] { try all(TagRecord.self) }
  public func tag(_ id: TagID) throws(FolioError) -> TagRecord? { try record(TagRecord.self, id.ref) }
  public func pageTags(of page: PageID) throws(FolioError) -> [PageTagRecord] { try records(PageTagRecord.self, owner: page.text) }
  public func pageTags(with tag: TagID) throws(FolioError) -> [PageTagRecord] { try records(PageTagRecord.self, parent: tag.text) }

  public func templates() throws(FolioError) -> [TemplateRecord] { try all(TemplateRecord.self) }
  public func template(_ id: TemplateID) throws(FolioError) -> TemplateRecord? { try record(TemplateRecord.self, id.ref) }
  public func versions(of page: PageID) throws(FolioError) -> [VersionRecord] { try records(VersionRecord.self, owner: page.text) }
  public func conflicts(on page: PageID) throws(FolioError) -> [ConflictRecord] { try records(ConflictRecord.self, owner: page.text) }
  public func settings() throws(FolioError) -> SettingsRecord { try record(SettingsRecord.self, FolioKey.settings.ref) ?? SettingsRecord() }
}
