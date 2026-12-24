import Foundation
import GRDB
import ShadowCore

/// The rows of a database whose titles hold some words, for picking a relation's targets: those that begin with them first, then in the owner's order.
public struct RowChoices: Sendable, Equatable {
  public struct Choice: Sendable, Equatable, Identifiable {
    public let id: PageID
    public let label: PageLabel
  }

  public let rows: [Choice]
  /// Whether more rows match than were asked for.
  public let hasMore: Bool

  /// Observe `.page`. Rows in the trash are left out.
  public static func load(of database: PageID, matching text: String = "", limit: Int = 50, in reads: IndexReads) throws(FolioError) -> RowChoices {
    let wanted = TextFolding.searchable(text.trimmingCharacters(in: .whitespacesAndNewlines))
    let sql = """
      SELECT key, json_extract(members, '$.title'), json_extract(members, '$.icon') FROM \(IndexTable.name(of: .page))
      WHERE owner = ? AND json_extract(members, '$.trashed') IS NULL ORDER BY parent, rank, key
      """
    return try reads.run { connection in
      var starting = [Choice]()
      var holding = [Choice]()
      let found = try Row.fetchCursor(connection, sql: sql, arguments: [ContainerKey.text(.database(database))])
      while starting.count <= limit, let row = try found.next() {
        let title: String = row[1] ?? ""
        let folded = wanted.isEmpty ? "" : TextFolding.searchable(title)
        let isStart = folded.hasPrefix(wanted)
        guard isStart || (holding.count <= limit && folded.range(of: wanted) != nil), let id = PageID(row[0] as String) else { continue }
        let choice = Choice(id: id, label: PageLabel(title: title, icon: IndexReads.value(PageIcon.self, row[2])))
        if isStart { starting.append(choice) } else { holding.append(choice) }
      }
      let all = starting + holding
      return RowChoices(rows: Array(all.prefix(max(limit, 0))), hasMore: all.count > limit)
    }
  }
}
