import GRDB
import ShadowCore

/// The beginning of rows' pages, for cards that show content: a few lines of text and the first picture among the first blocks.
public struct RowPreviews: Sendable, Equatable {
  public struct Preview: Sendable, Equatable {
    public let lines: [String]
    public let picture: FileReference?

    public var isEmpty: Bool { lines.isEmpty && picture == nil }
  }

  /// What a card observes beside `DatabaseContext.kinds`.
  public static let kinds: Set<FolioKind> = [.block]

  private let previews: [PageID: Preview]

  /// Nil for a page without content.
  public subscript(row: PageID) -> Preview? { previews[row] }

  /// Reads the first `depth` blocks at the top of each page; ask only for the cards on screen and a few around them.
  public static func load(_ rows: [PageID], lines: Int = 4, depth: Int = 12, in reads: IndexReads) throws(FolioError) -> RowPreviews {
    let table = IndexTable.name(of: .block)
    let sql = """
      WHERE owner IN (SELECT value FROM json_each(?1)) AND parent = '' AND (rank, key) <= (
        SELECT last.rank, last.key FROM (SELECT rank, key FROM \(table) other WHERE other.owner = \(table).owner AND other.parent = '' ORDER BY rank, key LIMIT ?2) last
        ORDER BY last.rank DESC, last.key DESC LIMIT 1)
      ORDER BY owner, parent, rank, key
      """
    let blocks = try reads.fetch(BlockRecord.self, sql, [IndexReads.list(Set(rows).map(\.text)), max(depth, 1)])
    let previews = Dictionary(grouping: blocks, by: \.place.page).mapValues { blocks in
      let words = blocks.compactMap { $0.text?.text }.filter { !$0.isBlank }.map(\.plain)
      let picture = blocks.lazy.compactMap { $0.type == .image ? $0.attributes.file : nil }.first
      return Preview(lines: Array(words.prefix(max(lines, 0))), picture: picture)
    }
    return RowPreviews(previews: previews.filter { !$0.value.isEmpty })
  }
}
