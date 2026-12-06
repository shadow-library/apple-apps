import Foundation

public enum LibrarySort: String, CaseIterable, Sendable {
  case recent
  case title
  case progress
  case dateAdded
}

public struct LibraryQuery: Hashable, Sendable {
  public var status: LibraryStatus?
  public var shelf: UUID?
  public var followedOnly: Bool
  public var search: String
  public var sort: LibrarySort

  public init(status: LibraryStatus? = nil, shelf: UUID? = nil, followedOnly: Bool = false, search: String = "", sort: LibrarySort = .recent) {
    self.status = status
    self.shelf = shelf
    self.followedOnly = followedOnly
    self.search = search
    self.sort = sort
  }
}

public struct LibraryItem: Equatable, Sendable {
  public let work: WorkRecord
  public let status: ReaderChoice<LibraryStatus>?
  public let rating: Int?
  public let shelves: [UUID]
  public let addedAtMillis: Int64?
  public let finishedAtMillis: Int64?
  public let progress: MergedProgress?
  public let bookFraction: Double?
  public let newChapters: Int?
  public let isOnDevice: Bool

  public var hasNewChapters: Bool { (newChapters ?? 0) > 0 }
  public var lastReadAtMillis: Int64? { progress?.current.updatedAtMillis }
}

public struct LibraryList: Equatable, Sendable {
  public let items: [LibraryItem]
}

public struct ContinueReadingEntry: Equatable, Sendable {
  public let item: LibraryItem
  public let anchor: ReadingAnchor
}

public struct NovelDetail: Equatable, Sendable {
  public let item: LibraryItem
  public let bookmarks: [BookmarkRecord]
  public let shelves: [ShelfRecord]

  public var followed: Bool { item.work.followed }
}

public struct ShelfSummary: Equatable, Sendable {
  public let shelf: ShelfRecord
  public let count: Int
}

public struct ShelfList: Equatable, Sendable {
  public let shelves: [ShelfSummary]
}

public struct ProgressConflict: Equatable, Sendable {
  public let novel: NovelID
  public let local: DeviceProgress
  public let remote: DeviceProgress
  public let chaptersAhead: Int

  public var otherDeviceName: String { remote.deviceName }
}
