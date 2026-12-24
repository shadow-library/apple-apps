import Foundation
import GRDB

/// The workspace's tags by name, each with how many live pages have it.
public struct TagList: Sendable, Equatable {
  public static let kinds: Set<FolioKind> = [.tag, .pageTag, .page, .template]

  public struct Item: Sendable, Hashable, Identifiable {
    public let tag: TagRecord
    public let pageCount: Int

    public var id: TagID { tag.id }

    public func hash(into hasher: inout Hasher) { hasher.combine(tag.id) }
  }

  public let items: [Item]

  /// The locale orders the names.
  public static func load(locale: Locale? = nil, in reads: IndexReads) throws(FolioError) -> TagList {
    let tags = try reads.tags()
    let links = try reads.run { database in
      try Row.fetchAll(database, sql: "SELECT parent, owner FROM \(IndexTable.name(of: .pageTag))").compactMap { row in
        TagID(row[0] as String).flatMap { tag in PageID(row[1] as String).map { (tag, $0) } }
      }
    }
    let ancestry = try PageAncestry(of: Set(links.map(\.1)), in: reads)
    let counts = links.reduce(into: [TagID: Int]()) { counts, link in if ancestry.isLive(link.1) { counts[link.0, default: 0] += 1 } }
    let items = tags.map { Item(tag: $0, pageCount: counts[$0.id] ?? 0) }
    return TagList(items: items.sorted { TextOrder.precedes(($0.tag.name, $0.id.text), ($1.tag.name, $1.id.text), locale) })
  }

  /// The tag of a name as `TagWrites.create` compares it.
  public func tag(named name: String) -> TagRecord? {
    let folded = TagName.folded(name)
    return items.filter { TagName.folded($0.tag.name) == folded }.map(\.tag).min { $0.id < $1.id }
  }

  /// Tags whose name has the text in it, those that begin with it first, for choosing one while typing.
  public func matching(_ text: String) -> [TagRecord] {
    let folded = TagName.folded(text)
    guard !folded.isEmpty else { return items.map(\.tag) }
    let found = items.map { (tag: $0.tag, name: TagName.folded($0.tag.name)) }.filter { $0.name.contains(folded) }
    return found.filter { $0.name.hasPrefix(folded) }.map(\.tag) + found.filter { !$0.name.hasPrefix(folded) }.map(\.tag)
  }
}

/// The live pages with one tag, those edited last first.
public struct TaggedPages: Sendable, Equatable {
  public static let kinds: Set<FolioKind> = [.tag, .pageTag, .page, .template]

  /// Nil when the tag is gone.
  public let tag: TagRecord?
  public let pages: [RecentPage]

  public static func load(_ tag: TagID, in reads: IndexReads) throws(FolioError) -> TaggedPages {
    guard let record = try reads.tag(tag) else { return TaggedPages(tag: nil, pages: []) }
    let tagged = Set(try reads.pageTags(with: tag).map(\.page))
    let ancestry = try PageAncestry(of: tagged, in: reads)
    let stubs = ancestry.stubs.values.filter { tagged.contains($0.id) && ancestry.isLive($0.id) }.sorted(by: PageStub.newestFirst)
    return TaggedPages(tag: record, pages: stubs.map { RecentPage(page: $0.summary, time: $0.editedAt, path: ancestry.path(of: $0.id).map(\.summary)) })
  }
}

enum TextOrder {
  /// Names as a reader sorts them, numbers by value, and names that read the same by key so that the order never changes by itself.
  static func precedes(_ first: (name: String, key: String), _ second: (name: String, key: String), _ locale: Locale?) -> Bool {
    let order = first.name.compare(second.name, options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive, .numeric], range: nil, locale: locale)
    return order == .orderedSame ? first.key < second.key : order == .orderedAscending
  }
}
