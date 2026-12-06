import ReaderCore

extension StorageAccessibilityID {
  static func novelRow(_ novel: NovelID) -> String { novelRow(novel: novel.text) }
  static func removeRow(_ novel: NovelID) -> String { removeRow(novel: novel.text) }
}
