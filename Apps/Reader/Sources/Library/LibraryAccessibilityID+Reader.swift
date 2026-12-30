import ReaderCore

extension LibraryAccessibilityID {
  static func gridRow(_ novel: NovelID) -> String { gridRow(novel: novel.text) }
  static func listRow(_ novel: NovelID) -> String { listRow(novel: novel.text) }
  static func options(_ novel: NovelID) -> String { options(novel: novel.text) }
  static func chapterRow(_ chapter: ChapterID) -> String { chapterRow(chapter: chapter.text) }
  static func layoutOption(_ layout: LibraryLayout) -> String { layoutOption(key: layout.rawValue) }

  static func sortOption(_ sort: LibrarySort) -> String {
    let key =
      switch sort {
      case .recent: "recent"
      case .title: "title"
      case .progress: "progress"
      case .dateAdded: "date-added"
      }
    return sortOption(key: key)
  }
}
