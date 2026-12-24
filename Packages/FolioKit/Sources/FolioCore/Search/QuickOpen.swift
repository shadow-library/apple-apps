import Foundation

public struct QuickOpenMatch: Sendable, Hashable, Identifiable {
  public let page: PageSummary
  /// Where the page is, outermost first.
  public let path: [PageSummary]
  /// What to mark in the title, in UTF-16 offsets.
  public let ranges: [Range<Int>]

  public var id: PageID { page.id }
}

/// The titles of every live page, folder, database and row, read once when the command palette opens and then matched with each keystroke. A title is found by its
/// beginning, any part of it, its words in any order, their beginnings (`mno` finds “Meeting Notes”) and, when little else is found, with a letter or two wrong.
public struct QuickOpen: Sendable, Equatable {
  public static let maximumLength = 80

  private struct Entry: Sendable, Equatable {
    let page: PageSummary
    let parent: PageID?
    let editedAt: Int64
    let openedAt: Int64?
    /// How much a page opened lately on this device comes before one that matches about as well.
    let boost: Int
    let title: FoldedText
  }

  private let entries: [Entry]
  private let places: [PageID: Int]

  public var count: Int { entries.count }

  public static func load(in reads: IndexReads) throws(FolioError) -> QuickOpen {
    let ancestry = try PageAncestry(completing: try reads.stubs(""), in: reads)
    return QuickOpen(ancestry, opened: try RecentTable.times(in: reads))
  }

  init(_ ancestry: PageAncestry, opened: [PageID: Int64]) {
    let live = ancestry.stubs.values.filter { ancestry.isLive($0.id) }
    let latest = opened.sorted { $0.value == $1.value ? $0.key < $1.key : $0.value > $1.value }.enumerated()
    let boosts = Dictionary(latest.map { ($1.key, max(60 - 2 * $0, 10)) }) { first, _ in first }
    entries = live.map { page in
      Entry(
        page: page.summary, parent: ancestry.parent(of: page.id), editedAt: page.editedAt, openedAt: opened[page.id], boost: boosts[page.id] ?? 0,
        title: FoldedText(page.summary.title))
    }.sorted(by: Self.latestFirst)
    places = Dictionary(uniqueKeysWithValues: entries.enumerated().map { ($1.page.id, $0) })
  }

  /// The best matches first. An empty text gives the pages opened last on this device, then those edited last.
  public func matches(for text: String, limit: Int = 30) -> [QuickOpenMatch] {
    let limit = max(limit, 0)
    let query = FuzzyQuery(String(text.prefix(Self.maximumLength)))
    guard !query.isEmpty else { return entries.prefix(limit).map { match($0, []) } }
    var found = entries.compactMap { entry in query.score(entry.title).map { (entry, score: $0 + entry.boost, isTypo: false) } }
    if found.count < 3 {
      let known = Set(found.map(\.0.page.id))
      found += entries.filter { !known.contains($0.page.id) }.compactMap { entry in query.typoScore(entry.title).map { (entry, score: $0, isTypo: true) } }
    }
    // The entries are in order of use already, which sorting by offset keeps between equal scores.
    let best = found.enumerated().sorted { $0.element.score == $1.element.score ? $0.offset < $1.offset : $0.element.score > $1.element.score }
    return best.prefix(limit).map { match($0.element.0, $0.element.isTypo ? query.typoRanges(in: $0.element.0.title) : query.ranges(in: $0.element.0.title)) }
  }

  private func match(_ entry: Entry, _ ranges: [Range<Int>]) -> QuickOpenMatch {
    var path = [PageSummary]()
    var next = entry.parent
    while let id = next, let place = places[id] {
      path.append(entries[place].page)
      next = entries[place].parent
    }
    return QuickOpenMatch(page: entry.page, path: path.reversed(), ranges: ranges)
  }

  private static func latestFirst(_ first: Entry, _ second: Entry) -> Bool {
    if first.openedAt != second.openedAt { return first.openedAt ?? .min > second.openedAt ?? .min }
    return first.editedAt == second.editedAt ? first.page.id < second.page.id : first.editedAt > second.editedAt
  }
}
