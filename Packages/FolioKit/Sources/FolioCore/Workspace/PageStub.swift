import Foundation
import GRDB
import ShadowCore

/// The few fields lists of many pages need, read without decoding the whole record.
struct PageStub: Sendable, Hashable, Identifiable {
  let summary: PageSummary
  let container: PageContainer
  let rank: String
  let createdAt: Int64
  let editedAt: Int64
  let favorite: Rank?
  let trashedAt: Int64?

  var id: PageID { summary.id }

  static func inOrder(_ first: PageStub, _ second: PageStub) -> Bool {
    first.rank == second.rank ? first.id < second.id : first.rank.utf8.lexicographicallyPrecedes(second.rank.utf8)
  }

  static func newestFirst(_ first: PageStub, _ second: PageStub) -> Bool { first.editedAt == second.editedAt ? first.id < second.id : first.editedAt > second.editedAt }
}

extension IndexReads {
  static let pageTable = IndexTable.name(of: .page)

  /// `clause` follows `FROM fo_index_page AS page`; values go in `arguments`, never in the text.
  func stubs(_ clause: String, _ arguments: StatementArguments = []) throws(FolioError) -> [PageStub] {
    try run { database in
      let rows = try Row.fetchCursor(
        database,
        sql: """
          SELECT page.key, page.owner, page.rank, json_extract(page.members, '$.variant'), json_extract(page.members, '$.title'), json_extract(page.members, '$.icon.emoji'),
            json_extract(page.members, '$.icon'), json_extract(page.members, '$.locked'), json_extract(page.members, '$.created_at'), json_extract(page.members, '$.edited_at'),
            json_extract(page.members, '$.favorite'), json_extract(page.members, '$.trashed')
          FROM \(Self.pageTable) AS page \(clause)
          """, arguments: arguments)
      var stubs = [PageStub]()
      while let row = try rows.next() { if let stub = PageStub(row) { stubs.append(stub) } }
      return stubs
    }
  }

  func stubs(of ids: some Sequence<PageID>) throws(FolioError) -> [PageStub] { try stubs("WHERE page.key IN (SELECT value FROM json_each(?))", [KeyList.text(ids)]) }
}

extension PageStub {
  fileprivate init?(_ row: Row) {
    guard let id = PageID(row[0] as String), let container = PageContainer(indexed: row[1]), let variant: String = row[3] else { return nil }
    // An emoji, which most icons are, needs no JSON decoder, and a list reads thousands of them.
    let icon = (row[5] as String?).map(PageIcon.emoji) ?? (row[6] as String?).flatMap { try? CanonicalJSON.decode(Data($0.utf8), mode: .lenient) }.flatMap(PageIcon.init(stored:))
    summary = PageSummary(
      id: id, variant: StoredChoice(rawValue: variant), title: row[4] ?? "", icon: icon, isRow: container.isDatabase, isLocked: (row[7] as Int64?) == 1)
    self.container = container
    rank = row[2]
    createdAt = row[8] ?? 0
    editedAt = row[9] ?? createdAt
    favorite = (row[10] as String?).flatMap { Rank($0) }
    trashedAt = row[11]
  }
}

extension PageContainer {
  /// Reads the text `ContainerKey` writes.
  init?(indexed text: String) {
    let parts = text.split(separator: ":", maxSplits: 1)
    guard let name = parts.first else { return nil }
    self.init(name: String(name), owner: parts.count == 2 ? String(parts[1]) : nil)
  }
}

/// Many keys as the one argument `json_each` takes, since a statement allows only so many arguments.
enum KeyList {
  static func text(_ ids: some Sequence<FolioID<some FolioScope>>) -> String { text(ids.map(\.text)) }

  static func text(_ keys: [String]) -> String { String(decoding: CanonicalJSON.encode(.array(keys.map { .string($0) })), as: UTF8.self) }
}
