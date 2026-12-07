import Foundation

nonisolated enum StorageAccessibilityID {
  static let total = "reader.storage.screen.total"
  static let empty = "reader.storage.screen.empty"
  static let failed = "reader.storage.screen.failed"
  static let searchIndexSize = "reader.storage.screen.search-index-size"
  static let clearSearchIndex = "reader.storage.screen.clear-search-index"
  static let coverCacheSize = "reader.storage.screen.cover-cache-size"
  static let clearCoverCache = "reader.storage.screen.clear-cover-cache"
  static let offload = "reader.storage.screen.offload"
  static let removeConfirm = "reader.storage.remove.confirm"
  static let removeCancel = "reader.storage.remove.cancel"
  static let offloadConfirm = "reader.storage.offload.confirm"
  static let offloadCancel = "reader.storage.offload.cancel"
  static let alertOK = "reader.storage.alert.ok"
  static let noticeFreed = "reader.storage.screen.notice-freed"
  static let noticeFreedBySync = "reader.storage.screen.notice-freed-by-sync"
  static let noticeFreedLater = "reader.storage.screen.notice-freed-later"

  static let novelRowBase = "reader.storage.screen.novel"
  static let removeRowBase = "reader.storage.screen.remove"

  static func novelRow(novel: String) -> String { "\(novelRowBase).row.\(RowKey.make(novel))" }
  static func removeRow(novel: String) -> String { "\(removeRowBase).row.\(RowKey.make(novel))" }

  static let fixed: [String] = [
    total,
    empty,
    failed,
    searchIndexSize,
    clearSearchIndex,
    coverCacheSize,
    clearCoverCache,
    offload,
    removeConfirm,
    removeCancel,
    offloadConfirm,
    offloadCancel,
    alertOK,
    noticeFreed,
    noticeFreedBySync,
    noticeFreedLater,
  ]
}
