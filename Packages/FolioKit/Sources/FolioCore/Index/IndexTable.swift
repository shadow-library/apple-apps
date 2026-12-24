import Foundation
import GRDB
import ShadowCore
import ShadowStore

/// A kind the index lists: what a record hangs from, and its order there.
protocol IndexedRecord: FolioRecord {
  /// The first thing lists are asked by: a container, a page, a database.
  var indexOwner: String { get }
  /// A second key inside the owner, or an empty text.
  var indexParent: String { get }
  var indexRank: String { get }
}

extension IndexedRecord {
  var indexParent: String { "" }
  var indexRank: String { "" }
}

/// One table for each kind, holding every live record as it was last merged, so that a page, a database or a list is one indexed query. Rows depend on their own
/// record alone, which is what makes an index kept up to date equal one built from scratch.
enum IndexTable {
  static let prefix = "fo_index_"

  static func name(of kind: FolioKind) -> String { prefix + kind.rawValue.dropFirst("fo_".count) }

  static func definition(of kind: FolioKind) -> String {
    let table = name(of: kind)
    return """
      CREATE TABLE \(table) (
        key TEXT PRIMARY KEY, owner TEXT NOT NULL, parent TEXT NOT NULL, rank TEXT NOT NULL, members TEXT NOT NULL
      ) STRICT, WITHOUT ROWID;
      CREATE INDEX \(table)_place ON \(table) (owner, parent, rank, key);
      """
  }
}

/// The text a page's container has in the index.
enum ContainerKey {
  static func text(_ container: PageContainer) -> String { container.ownerText.map { "\(container.name):\($0)" } ?? container.name }
}

extension PageRecord: IndexedRecord {
  var indexOwner: String { ContainerKey.text(place.container) }
  var indexRank: String { place.rank.text }
}

extension BlockRecord: IndexedRecord {
  var indexOwner: String { place.page.text }
  var indexParent: String { place.parent?.text ?? "" }
  var indexRank: String { place.rank.text }
}

extension TagRecord: IndexedRecord { var indexOwner: String { "" } }

extension PageTagRecord: IndexedRecord {
  var indexOwner: String { page.text }
  var indexParent: String { tag.text }
}

extension PropertyRecord: IndexedRecord {
  var indexOwner: String { database.text }
  var indexRank: String { rank.text }
}

extension OptionRecord: IndexedRecord {
  var indexOwner: String { property.text }
  var indexRank: String { rank.text }
}

extension CellRecord: IndexedRecord {
  var indexOwner: String { row.text }
  var indexParent: String { property.text }
}

extension ViewRecord: IndexedRecord {
  var indexOwner: String { database.text }
  var indexRank: String { rank.text }
}

extension TemplateRecord: IndexedRecord {
  var indexOwner: String { database?.text ?? "" }
  var indexRank: String { rank.text }
}

extension VersionRecord: IndexedRecord {
  var indexOwner: String { page.text }
  /// Oldest first; the padding keeps byte order the order of time.
  var indexRank: String { String(repeating: "0", count: max(16 - String(createdAt).count, 0)) + String(createdAt) }
}

extension ConflictRecord: IndexedRecord {
  var indexOwner: String { page.text }
  var indexParent: String { block.text }
}

extension SettingsRecord: IndexedRecord { var indexOwner: String { "" } }
