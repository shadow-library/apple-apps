import Foundation
import GRDB
import ShadowStore

/// Which of a page's versions go: every one of the last day stays, then the newest of each day for thirty days, then the newest of each week. In every stretch the
/// newest is what stays, so two devices that thin the same page, whatever each of them has seen, never take away all of a stretch between them. Days and
/// weeks are those of UTC, which every device agrees on.
enum VersionThinning {
  static let day: Int64 = 86_400_000
  static let hour: Int64 = 3_600_000
  static let dailyStretch = 30 * day
  /// The most versions a page keeps. Named ones are never thinned out and leave less room for the others, though never none.
  static let limit = 100
  static let least = 20

  struct Item: Sendable {
    let id: VersionID
    let createdAt: Int64
    var isKept = false
  }

  static func surplus(_ items: [Item], now: Int64) -> [VersionID] {
    let newestFirst = items.filter { !$0.isKept }.sorted { ($0.createdAt, $0.id) > ($1.createdAt, $1.id) }
    let room = max(limit - (items.count - newestFirst.count), least)
    var kept = newest(of: newestFirst) { item in
      switch now - item.createdAt {
      case ..<day: nil
      case ..<dailyStretch: .day(floorDivide(item.createdAt, day))
      // The first day of 1970 was a Thursday; weeks begin on Monday.
      default: .week(floorDivide(floorDivide(item.createdAt, day) + 3, 7))
      }
    }
    // A day of steady writing gives up its closest versions before an older week gives up its only one.
    if kept.count > room { kept = newest(of: kept) { item in now - item.createdAt < day ? .hour(floorDivide(item.createdAt, hour)) : nil } }
    let staying = Set(kept.prefix(room).map(\.id))
    return newestFirst.map(\.id).filter { !staying.contains($0) }
  }

  private enum Stretch: Hashable {
    case hour(Int64)
    case day(Int64)
    case week(Int64)
  }

  /// The first item of each stretch, and every item that is in none.
  private static func newest(of items: [Item], _ stretch: (Item) -> Stretch?) -> [Item] {
    var seen = Set<Stretch>()
    return items.filter { item in stretch(item).map { seen.insert($0).inserted } ?? true }
  }

  private static func floorDivide(_ value: Int64, _ divisor: Int64) -> Int64 { (value - (value % divisor + divisor) % divisor) / divisor }
}

extension VersionWrites {
  /// Deletes the automatic versions that older ones are thinned out to, on every page, and returns how many went. Named versions are never touched, nor are
  /// those kept before a restore for thirty days.
  @discardableResult
  public func thin() async throws(FolioError) -> Int {
    let now = workspace.moment().millis
    let surplus = try await workspace.read { reads in try Self.surplus(now: now, in: reads) }
    return try await purge(surplus)
  }

  static func surplus(now: Int64, in reads: IndexReads) throws(FolioError) -> [VersionID] {
    let pages = try pagesToThin(now: now, in: reads)
    var surplus = [VersionID]()
    for start in stride(from: 0, to: pages.count, by: batch) {
      for items in try items(of: pages[start..<min(start + batch, pages.count)], now: now, in: reads) { surplus += VersionThinning.surplus(items, now: now) }
    }
    return surplus
  }

  private static let batch = 100

  /// The pages that would lose a version if none was named, told from the index alone, so that a workspace with nothing to thin is looked through quickly.
  private static func pagesToThin(now: Int64, in reads: IndexReads) throws(FolioError) -> [String] {
    try reads.run { database in
      let rows = try Row.fetchCursor(database, sql: "SELECT owner, rank, key FROM \(IndexTable.name(of: .version)) ORDER BY owner, parent, rank, key")
      var pages = [String]()
      var page = ""
      var items = [VersionThinning.Item]()
      func close() {
        if items.count > 1, !VersionThinning.surplus(items, now: now).isEmpty { pages.append(page) }
        items = []
      }
      while let row = try rows.next() {
        let owner: String = row["owner"]
        if owner != page {
          close()
          page = owner
        }
        guard let id = VersionID(row["key"] as String), let createdAt = Int64(row["rank"] as String) else { continue }
        items.append(VersionThinning.Item(id: id, createdAt: createdAt))
      }
      close()
      return pages
    }
  }

  private static func items(of pages: ArraySlice<String>, now: Int64, in reads: IndexReads) throws(FolioError) -> [[VersionThinning.Item]] {
    try reads.run { database in
      let marks = databaseQuestionMarks(count: pages.count)
      let rows = try Row.fetchCursor(
        database,
        sql: """
          SELECT owner, key, json_extract(members, '$.created_at') AS created_at, json_extract(members, '$.reason') AS reason, json_extract(members, '$.name') IS NOT NULL AS is_named
          FROM \(IndexTable.name(of: .version)) WHERE owner IN (\(marks))
          """, arguments: StatementArguments(pages))
      var items = [String: [VersionThinning.Item]]()
      while let row = try rows.next() {
        guard let id = VersionID(row["key"] as String) else { continue }
        let createdAt: Int64 = row["created_at"]
        let isKept =
          switch VersionReason(rawValue: row["reason"]) {
          case .automatic: false
          case .beforeRestore: now - createdAt < VersionThinning.dailyStretch
          case .named, nil: true
          }
        items[row["owner"], default: []].append(VersionThinning.Item(id: id, createdAt: createdAt, isKept: isKept || row["is_named"]))
      }
      return items.sorted { $0.key < $1.key }.map(\.value)
    }
  }
}
