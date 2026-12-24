import Foundation
import GRDB
import ShadowCore
import ShadowStore

/// A text that was lost to another device's, beside what is in its place now.
public struct ConflictItem: Equatable, Sendable, Identifiable {
  public let id: ConflictID
  public let page: PageID
  public let pageTitle: String
  public let pageIcon: PageIcon?
  public let block: BlockID
  /// Which caption or cell of the block the text is of; nil for the block's own text.
  public let place: AttributePlace?
  /// Unknown types included; nil when the block was removed.
  public let type: StoredChoice<BlockType>?
  /// What is there now, empty for a cell whose column is gone; nil when the block was removed, by a device that had not seen the kept text or by the owner since.
  public let current: RichText?
  public let kept: RichText
  /// From the kept text to the current one: what was removed is only in the kept text, what was added only in the current one.
  public let diff: TextDiff
  /// When it was noticed, in milliseconds since 1970.
  public let keptAt: Int64

  /// Where to take the owner to; nil for a place only a newer build knows.
  public var textPlace: TextPlace? {
    switch place {
    case nil: .text(block)
    case .caption: .caption(block)
    case .cell(let column): .cell(block, column: column)
    case .unknown: nil
    }
  }
}

/// Every text waiting for the owner's choice, the newest first. Those of a page in the trash wait until it is taken out. Observe `ConflictList.kinds`.
public struct ConflictList: Equatable, Sendable {
  public static let kinds: Set<FolioKind> = [.conflict, .block, .page]

  public let items: [ConflictItem]

  public static func load(in reads: IndexReads) throws(FolioError) -> ConflictList { ConflictList(items: try items(try reads.all(ConflictRecord.self), in: reads)) }

  /// The conflicts of one page's blocks.
  public static func load(on page: PageID, in reads: IndexReads) throws(FolioError) -> ConflictList {
    // A block may have moved to another page since its conflict was kept, so the page is asked of the block.
    let conflicts = try reads.fetch(
      ConflictRecord.self, "WHERE owner = ? OR parent IN (SELECT key FROM \(IndexTable.name(of: .block)) WHERE owner = ?) ORDER BY key", [page.text, page.text])
    return ConflictList(items: try items(conflicts, in: reads).filter { $0.page == page })
  }

  /// How many `load(in:)` lists, for a badge.
  public static func count(in reads: IndexReads) throws(FolioError) -> Int { try open(try reads.all(ConflictRecord.self), in: reads).count }

  private typealias Open = (conflict: ConflictRecord, page: PageRecord, block: BlockRecord?)

  private static func items(_ conflicts: [ConflictRecord], in reads: IndexReads) throws(FolioError) -> [ConflictItem] {
    try open(conflicts, in: reads).sorted { ($0.conflict.keptAt, $0.conflict.id) > ($1.conflict.keptAt, $1.conflict.id) }.map { conflict, page, block in
      let current = block?.text(at: conflict.place)
      return ConflictItem(
        id: conflict.id, page: page.id, pageTitle: page.title, pageIcon: page.icon, block: conflict.block, place: conflict.place, type: block?.type, current: current,
        kept: conflict.text,
        diff: TextDiff(from: conflict.text, to: current ?? .empty), keptAt: conflict.keptAt)
    }
  }

  /// Leaves out a conflict whose block says the kept text again in its place, and one on a page that is in the trash or not here.
  private static func open(_ conflicts: [ConflictRecord], in reads: IndexReads) throws(FolioError) -> [Open] {
    guard !conflicts.isEmpty else { return [] }
    let blocks = try reads.blocks(conflicts.map(\.block))
    let pages = try reads.pagesOutOfTrash(Set(conflicts.map { blocks[$0.block]?.place.page ?? $0.page }))
    return conflicts.compactMap { conflict in
      let block = blocks[conflict.block]
      guard let page = pages[block?.place.page ?? conflict.page], !conflict.isSettled(by: block) else { return nil }
      return (conflict, page, block)
    }
  }
}

extension IndexReads {
  /// Those of the pages that are neither in the trash nor inside a page that is, read a level of ancestors at a time.
  func pagesOutOfTrash(_ ids: Set<PageID>) throws(FolioError) -> [PageID: PageRecord] {
    var known = try pages(ids)
    var level = Set(known.values.compactMap(\.place.container.parent)).subtracting(known.keys)
    while !level.isEmpty {
      let parents = try pages(level)
      known.merge(parents) { first, _ in first }
      level = Set(parents.values.compactMap(\.place.container.parent)).subtracting(known.keys)
    }
    func isOut(_ page: PageRecord) -> Bool {
      var seen = Set<PageID>()
      var next: PageRecord? = page
      while let current = next, seen.insert(current.id).inserted {
        if current.trashedAt != nil { return false }
        next = current.place.container.parent.flatMap { known[$0] }
      }
      return true
    }
    return known.filter { ids.contains($0.key) && isOut($0.value) }
  }
}
