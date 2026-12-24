import FolioCore

nonisolated enum PageChoice {
  private static let shown = 60

  static func matches(for text: String, in titles: QuickOpen, purpose: BlockSheet.PagePurpose, from page: PageID) -> [QuickOpenMatch] {
    let found = titles.matches(for: text, limit: titles.count).lazy.filter { suits($0.page, purpose, from: page) }
    return Array(found.prefix(shown))
  }

  static func suits(_ page: PageSummary, _ purpose: BlockSheet.PagePurpose, from here: PageID) -> Bool {
    switch purpose {
    case .link, .mention: page.id != here
    case .database: page.variant == .known(.database)
    // Only a page with text of its own takes blocks, and a locked one takes none.
    case .move: page.id != here && page.variant == .known(.page) && !page.isLocked
    }
  }
}
