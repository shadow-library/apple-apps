import GRDB
import ShadowCore
import ShadowStore

/// Every change to a database's properties, options, cells, rows and views. Each call is one write: all of it happens or none of it.
public struct DatabaseWrites: Sendable {
  public let workspace: FolioWorkspace

  public init(_ workspace: FolioWorkspace) {
    self.workspace = workspace
  }

  func edit<Value: Sendable>(_ body: @Sendable (DatabaseEditing, inout WriteTransaction) throws -> Value) async throws(FolioError) -> Value {
    try await workspace.write { moment, transaction in try body(DatabaseEditing(moment: moment, reads: IndexReads(transaction)), &transaction) }
  }
}

/// What the changes of one write share. `reads` show the database as it was before the write.
struct DatabaseEditing {
  let moment: EditMoment
  let reads: IndexReads

  func database(_ id: PageID) throws(FolioError) -> PageRecord {
    guard let page = try reads.page(id), page.variant == .database else { throw FolioError(.databaseAbsent, "\(id) is not a database of the workspace.") }
    return page
  }

  /// A locked database keeps its properties, options and views as they are; its rows are pages with locks of their own.
  func requireUnlocked(_ id: PageID) throws(FolioError) {
    if try database(id).isLocked { throw FolioError(.databaseLocked, "The database \(id) is locked.") }
  }

  /// A live property whose database can be changed.
  func property(_ id: PropertyID) throws(FolioError) -> PropertyRecord {
    guard let property = try reads.property(id) else { throw .absent(id.ref) }
    try requireUnlocked(property.database)
    return property
  }

  /// Every row in the owner's order, those in the trash included, since they keep their places.
  func ranks(ofRowsIn database: PageID) throws(FolioError) -> [(id: PageID, rank: Rank)] {
    try reads.run { connection in
      let sql = "SELECT key, rank FROM \(IndexTable.name(of: .page)) WHERE owner = ? ORDER BY parent, rank, key"
      let rows = try Row.fetchCursor(connection, sql: sql, arguments: [ContainerKey.text(.database(database))])
      var ranks = [(id: PageID, rank: Rank)]()
      while let row = try rows.next() { if let id = PageID(row[0] as String), let rank = Rank(row[1]) { ranks.append((id, rank)) } }
      return ranks
    }
  }

  func cells(of property: PropertyRecord) throws(FolioError) -> [(row: PageID, value: CellValue)] { try reads.cells(of: property) }

  func write(_ value: CellValue?, of property: PropertyID, in row: PageID, _ transaction: inout WriteTransaction) throws(FolioError) {
    let record = CellRecord(row: row, property: property, value: value)
    if value == nil, try CellRecord.read(record.key, in: transaction).entry == nil { return }
    try record.save(in: &transaction)
  }
}

extension IndexReads {
  /// The cells of one property as they are stored, in every row, those in the trash included.
  func cells(of property: PropertyRecord) throws(FolioError) -> [(row: PageID, value: CellValue)] {
    let rows = IndexTable.name(of: .page)
    let sql = "WHERE parent = ? AND owner IN (SELECT key FROM \(rows) WHERE owner = ?) ORDER BY owner"
    return try fetch(CellRecord.self, sql, [property.id.text, ContainerKey.text(.database(property.database))]).compactMap { cell in
      cell.value.map { (cell.row, $0) }
    }
  }
}

enum DatabaseNames {
  static func clean(_ name: String) throws(FolioError) -> String {
    let name = OptionList.clean(name)
    guard !name.isEmpty else { throw FolioError(.databaseNameEmpty, "A name needs at least one character.") }
    return name
  }

  /// The name, or the name with the first number after it that no other has.
  static func free(_ name: String, among taken: some Sequence<String>) -> String {
    let taken = Set(taken.map(OptionList.key))
    guard taken.contains(OptionList.key(name)) else { return name }
    var number = 2
    while taken.contains(OptionList.key("\(name) \(number)")) { number += 1 }
    return "\(name) \(number)"
  }
}
