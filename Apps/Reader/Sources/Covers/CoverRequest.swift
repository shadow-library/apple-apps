import Foundation
import ReaderCore

nonisolated struct CoverRequest: Hashable, Sendable {
  let novel: NovelID
  let title: String
  let author: String?
  let firstTag: String?
  let revision: String?
  let isOnDevice: Bool

  init(novel: NovelID, title: String, author: String?, firstTag: String?, revision: String?, isOnDevice: Bool = true) {
    self.novel = novel
    self.title = title
    self.author = author
    self.firstTag = firstTag
    self.revision = revision
    self.isOnDevice = isOnDevice
  }

  init(work: WorkRecord, isOnDevice: Bool) {
    self.init(novel: work.novel, title: work.title, author: work.author, firstTag: work.tags.first, revision: work.revision, isOnDevice: isOnDevice)
  }

  init(item: LibraryItem) {
    self.init(work: item.work, isOnDevice: item.isOnDevice)
  }

  var spec: GenericCoverSpec { GenericCoverSpec(novelID: novel, title: title, author: author, firstTag: firstTag) }
}

nonisolated struct CoverBadges: Hashable, Sendable {
  static let none = CoverBadges(newChapters: nil, isOnDevice: true)

  let newChapters: Int?
  let isOnDevice: Bool

  init(newChapters: Int?, isOnDevice: Bool) {
    self.newChapters = newChapters.flatMap { $0 > 0 ? $0 : nil }
    self.isOnDevice = isOnDevice
  }

  init(item: LibraryItem) {
    self.init(newChapters: item.newChapters, isOnDevice: item.isOnDevice)
  }
}
