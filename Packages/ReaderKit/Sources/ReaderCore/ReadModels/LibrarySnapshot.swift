import Foundation
import ShadowStore

struct LibrarySnapshot: Sendable, Equatable {
  let works: [WorkRecord]
  let statuses: [NovelID: ReadingStatusRecord]
  let progress: [NovelID: [ReadingProgressRecord]]
  let shelves: [ShelfRecord]
  let bookmarks: [BookmarkRecord]

  static func read(in transaction: borrowing ReadTransaction) throws -> LibrarySnapshot {
    let works = try live(WorkRecord.listing(in: transaction)).sorted { $0.novel < $1.novel }
    let statuses = try live(ReadingStatusRecord.listing(in: transaction))
    let progress = try live(ReadingProgressRecord.listing(in: transaction))
    let shelves = try live(ShelfRecord.listing(in: transaction)).sorted { ($0.order, $0.id.uuidString) < ($1.order, $1.id.uuidString) }
    let bookmarks = try live(BookmarkRecord.listing(in: transaction)).sorted { ($0.createdAtMillis, $0.id.uuidString) < ($1.createdAtMillis, $1.id.uuidString) }
    return LibrarySnapshot(
      works: works, statuses: Dictionary(statuses.map { ($0.novel, $0) }) { first, _ in first }, progress: Dictionary(grouping: progress, by: \.novel), shelves: shelves,
      bookmarks: bookmarks)
  }

  private static func live<Record: ReaderRecord>(_ listing: ReaderListing<ReaderEntry<Record>>) -> [Record] {
    listing.entries.filter { !$0.isRemoved }.map(\.record)
  }
}
