import Foundation
import GRDB
import ShadowCore
import ShadowStore

/// One place that points to a page, or names it.
public struct Backlink: Sendable, Hashable, Identifiable {
  public enum Place: Sendable, Hashable {
    /// The block to open the page at.
    case block(BlockID)
    case cell(PropertyID, name: String?)
  }

  public let place: Place
  /// How it points there; empty for a mention without a link.
  public let kinds: Set<LinkKind>
  /// The words around the link; nil for a block or relation that has none.
  public let snippet: TextSnippet?

  public var id: Place { place }
}

/// The pages that link to one page, those edited last first. Pages in the trash and templates are left out, and so are the page's links to itself.
public struct Backlinks: Sendable, Equatable {
  public static let kinds: Set<FolioKind> = [.page, .block, .cell, .property, .template]

  public struct Group: Sendable, Hashable, Identifiable {
    public let page: PageSummary
    /// Where the page is, outermost first.
    public let path: [PageSummary]
    public let links: [Backlink]

    public var id: PageID { page.id }
  }

  public let groups: [Group]
  /// How many pages link to it, those beyond the limit too.
  public let pageCount: Int

  /// At most `limit` pages, with at most ten links of each.
  public static func load(to target: PageID, limit: Int = 100, in reads: IndexReads) throws(FolioError) -> Backlinks {
    let sources = try reads.run { database in
      try String.fetchAll(
        database, sql: "SELECT DISTINCT page FROM \(LinkTable.name) AS link WHERE target = ?1 AND page <> ?1 AND \(ShownCells.clause(for: "link.source"))",
        arguments: [target.text])
    }
    guard !sources.isEmpty else { return Backlinks(groups: [], pageCount: 0) }
    let ids = Set(sources.compactMap { PageID($0) })
    let ancestry = try PageAncestry(of: ids, in: reads)
    let live = ids.filter(ancestry.isLive).compactMap { ancestry.stubs[$0] }.sorted(by: PageStub.newestFirst)
    let shown = live.prefix(max(limit, 0))
    let links = try reads.links(from: shown.map(\.id), to: target)
    let groups = shown.map { page in Group(page: page.summary, path: ancestry.path(of: page.id).map(\.summary), links: links[page.id] ?? []) }
    return Backlinks(groups: groups, pageCount: live.count)
  }

  /// Texts on other pages that name a page by its whole title and do not link to it, those edited last first. A title of fewer than three characters is too common
  /// a word to look for.
  public static func unlinkedMentions(of target: PageID, limit: Int = 30, in reads: IndexReads) throws(FolioError) -> [Group] {
    guard let title = try reads.page(target)?.title.precomposedStringWithCanonicalMapping, SearchFolding.isIndexed(title), title.utf8.count <= 400 else { return [] }
    let texts = try reads.run { database in
      try Row.fetchAll(
        database,
        sql: """
          SELECT words.source, words.page, words.text FROM \(TextTable.search) JOIN \(TextTable.name) AS words ON words.id = \(TextTable.search).rowid
          WHERE \(TextTable.search) MATCH ? AND words.field = 'block' AND words.page <> ?
            AND NOT EXISTS (SELECT 1 FROM \(LinkTable.name) AS link WHERE link.source = words.source AND link.target = ?)
          ORDER BY words.id DESC LIMIT 500
          """, arguments: ["\"" + title.replacingOccurrences(of: "\"", with: "\"\"") + "\"", target.text, target.text])
    }
    var mentions = [PageID: [Backlink]]()
    for row in texts {
      guard let page = PageID(row["page"] as String), let block = BlockID(row["source"] as String), mentions[page]?.count ?? 0 < 10 else { continue }
      let text: String = row["text"]
      let ranges = SearchFolding.ranges(of: title, in: text, limit: 20).filter { WordBounds.isWhole($0, in: text) }
      if !ranges.isEmpty { mentions[page, default: []].append(Backlink(place: .block(block), kinds: [], snippet: TextSnippet(text, matches: ranges))) }
    }
    let ancestry = try PageAncestry(of: mentions.keys, in: reads)
    let live = mentions.keys.filter(ancestry.isLive).compactMap { ancestry.stubs[$0] }.sorted(by: PageStub.newestFirst)
    return live.prefix(max(limit, 0)).map { page in Group(page: page.summary, path: ancestry.path(of: page.id).map(\.summary), links: mentions[page.id] ?? []) }
  }
}

extension IndexReads {
  /// Up to ten links of each page, blocks before cells, blocks in the order they were made.
  fileprivate func links(from pages: [PageID], to target: PageID) throws(FolioError) -> [PageID: [Backlink]] {
    let rows = try run { database in
      try Row.fetchAll(
        database,
        sql: """
          SELECT source, kind FROM \(LinkTable.name) AS link
          WHERE target = ? AND page IN (SELECT value FROM json_each(?)) AND \(ShownCells.clause(for: "link.source"))
          """, arguments: [target.text, KeyList.text(pages)])
    }
    let kinds = rows.reduce(into: [String: Set<LinkKind>]()) { kinds, row in if let kind = LinkKind(rawValue: row[1]) { kinds[row[0], default: []].insert(kind) } }
    let keys = KeyList.text(Array(kinds.keys))
    var links = [PageID: [Backlink]]()
    for block in try fetch(BlockRecord.self, "WHERE key IN (SELECT value FROM json_each(?)) ORDER BY key", [keys]) where links[block.place.page]?.count ?? 0 < 10 {
      links[block.place.page, default: []].append(Backlink(place: .block(block.id), kinds: kinds[block.id.text] ?? [], snippet: block.snippet(around: target)))
    }
    let cells = try fetch(CellRecord.self, "WHERE key IN (SELECT value FROM json_each(?)) ORDER BY key", [keys])
    let properties = try fetch(PropertyRecord.self, "WHERE key IN (SELECT value FROM json_each(?))", [KeyList.text(Set(cells.map(\.property)))])
    let names = Dictionary(properties.map { ($0.id, $0.name) }) { first, _ in first }
    for cell in cells where links[cell.row]?.count ?? 0 < 10 {
      let snippet: TextSnippet? = if case .text(let text) = cell.value { text.snippet(around: target) } else { nil }
      links[cell.row, default: []].append(
        Backlink(place: .cell(cell.property, name: names[cell.property]), kinds: kinds[cell.ref.key.rawValue] ?? [], snippet: snippet))
    }
    return links
  }
}

extension BlockRecord {
  /// The first of its texts that points to the page.
  fileprivate func snippet(around target: PageID) -> TextSnippet? {
    let texts = [text?.text, attributes.caption].compactMap(\.self) + attributes.cells.sorted { $0.key < $1.key }.map(\.value)
    return texts.lazy.compactMap { $0.snippet(around: target) }.first
  }
}

extension RichText {
  fileprivate func snippet(around target: PageID) -> TextSnippet? {
    var ranges = [Range<Int>]()
    var start = 0
    for span in spans {
      let end = start + span.text.utf16.count
      switch span.style.target {
      case .page(let page) where page == target, .block(let page, _) where page == target: ranges.append(start..<end)
      default: break
      }
      start = end
    }
    return ranges.isEmpty ? nil : TextSnippet(plain, matches: SearchFolding.merged(ranges))
  }
}

/// Whether a match is a word of its own. Scripts written without spaces have no such bounds, so any match counts there.
enum WordBounds {
  static func isWhole(_ range: Range<Int>, in text: String) -> Bool {
    let units = text.utf16
    let start = units.index(units.startIndex, offsetBy: range.lowerBound)
    let end = units.index(start, offsetBy: range.count)
    guard start < end, start >= text.startIndex, end <= text.endIndex else { return false }
    let opens = start == text.startIndex || !joins(text[text.index(before: start)], text[start])
    return opens && (end == text.endIndex || !joins(text[text.index(before: end)], text[end]))
  }

  private static func joins(_ first: Character, _ second: Character) -> Bool { isLetter(first) && isLetter(second) }

  private static func isLetter(_ character: Character) -> Bool { (character.isLetter || character.isNumber) && !character.unicodeScalars.contains(where: isUnspaced) }

  /// Thai to Burmese, Khmer, kana and Chinese characters.
  private static func isUnspaced(_ scalar: Unicode.Scalar) -> Bool {
    switch scalar.value {
    case 0x0E00...0x109F, 0x1780...0x17FF, 0x3040...0x30FF, 0x3400...0x4DBF, 0x4E00...0x9FFF, 0xF900...0xFAFF, 0x20000...0x3FFFF: true
    default: false
    }
  }
}
