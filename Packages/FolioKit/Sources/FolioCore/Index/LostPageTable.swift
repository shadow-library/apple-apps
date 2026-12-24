import Foundation
import GRDB
import ShadowCore
import ShadowStore

/// Pages and blocks a sync deletes for good although this device had restored or edited them and not sent that yet, so that the deleting device cannot have seen
/// it. They are noted as the index held them, and `PageRecovery` puts them on new pages, since a deleted id is spent. Local to the device.
enum LostPageTable {
  static let name = "fo_local_lost_page"

  private static let definition = """
    CREATE TABLE IF NOT EXISTS \(name) (kind TEXT NOT NULL, key TEXT NOT NULL, page TEXT NOT NULL, members TEXT NOT NULL, PRIMARY KEY (kind, key)) STRICT, WITHOUT ROWID
    """

  /// Call it while the index still holds what the changes delete.
  static func note(_ touched: [EntityRef], in transaction: ReadTransaction) throws {
    let database = transaction.database
    var unsent: UnsentEdits?
    for ref in touched {
      guard let kind = FolioKind(ref.kind), kind == .block || kind == .page else { continue }
      guard let owner = try owner(of: ref, kind, in: database), try isPurged(ref, in: transaction) else { continue }
      let key = ref.key.rawValue
      let page = kind == .page ? key : owner
      var edits = try unsent ?? UnsentEdits(in: transaction)
      defer { unsent = edits }
      let reach = try edits.reach(of: page, in: transaction)
      guard reach != .nothing else { continue }
      var lost = kind == .block && (reach == .all || edits.blocks.contains(key)) ? [key] : []
      // The blocks of a page are deleted before it, so one that is left was not there for the deleting device.
      if kind == .page { lost += try blocks(of: page, in: database).filter { block in try BlockID(block).map { try !isPurged($0.ref, in: transaction) } ?? false } }
      if !lost.isEmpty || (kind == .page && reach == .all) { try keep(.page, page, of: page, in: database) }
      for block in lost { try keep(.block, block, of: page, in: database) }
    }
  }

  private static func keep(_ kind: FolioKind, _ key: String, of page: String, in database: Database) throws {
    try database.execute(sql: definition)
    try database.execute(
      sql: "INSERT OR REPLACE INTO \(name) (kind, key, page, members) SELECT ?, key, ?, members FROM \(IndexTable.name(of: kind)) WHERE key = ?",
      arguments: [kind.rawValue, page, key])
  }

  private static func owner(of ref: EntityRef, _ kind: FolioKind, in database: Database) throws -> String? {
    try String.fetchOne(database.cachedStatement(sql: "SELECT owner FROM \(IndexTable.name(of: kind)) WHERE key = ?"), arguments: [ref.key.rawValue])
  }

  private static func blocks(of page: String, in database: Database) throws -> [String] {
    try String.fetchAll(database, sql: "SELECT key FROM \(IndexTable.name(of: .block)) WHERE owner = ?", arguments: [page])
  }

  private static func isPurged(_ ref: EntityRef, in transaction: ReadTransaction) throws -> Bool {
    if case .purged = try transaction.state(of: ref) { true } else { false }
  }
}

/// What the owner did on this device that no other has seen.
private struct UnsentEdits {
  /// How much of a page would have been spared, had the deleting device seen it.
  enum Reach {
    case all
    case editedBlocks
    /// The owner put it in the trash here as well.
    case nothing
  }

  private(set) var blocks: Set<String> = []
  private var edited: Set<String> = []
  /// Pages taken out of the trash, or put somewhere else.
  private var moved: Set<String> = []
  private var trashed: Set<String> = []
  private var reaches: [String: Reach] = [:]

  init(in transaction: ReadTransaction) throws {
    for change in try transaction.unsentChanges() where change.kind == .set {
      let key = change.key.rawValue
      switch FolioKind(change.entity) {
      case .block: blocks.insert(key)
      case .page:
        edited.insert(key)
        if change.fields[PageField.place.rawValue] != nil { moved.insert(key) }
        guard let time = change.fields[PageField.trashed.rawValue] else { continue }
        if time.isNull {
          trashed.remove(key)
          moved.insert(key)
        } else {
          trashed.insert(key)
        }
      default: break
      }
    }
  }

  mutating func reach(of page: String, in transaction: ReadTransaction) throws -> Reach {
    if let known = reaches[page] { return known }
    let above = try PageID(page).map { try IndexReads(transaction).ancestors(of: $0).map(\.id.text) } ?? []
    let reach: Reach =
      if trashed.contains(page) || above.contains(where: trashed.contains) {
        .nothing
      } else if edited.contains(page) || above.contains(where: moved.contains) {
        .all
      } else {
        .editedBlocks
      }
    reaches[page] = reach
    return reach
  }
}
