import FolioCore

extension PageAccessibilityID {
  static func breadcrumb(_ page: PageID) -> String { "folio.page.breadcrumb.page.row.\(RowKey.make(page.text))" }
  static func subpage(_ page: PageID) -> String { "folio.page.text.subpage.row.\(RowKey.make(page.text))" }
  static func folderPage(_ page: PageID) -> String { "folio.page.folder.page.row.\(RowKey.make(page.text))" }
  static func heading(_ block: BlockID) -> String { "folio.page.outline.heading.row.\(RowKey.make(block.text))" }
  static func mentionPage(_ page: PageID) -> String { "folio.page.mentions.page.row.\(RowKey.make(page.text))" }
  static func mentionLink(_ block: BlockID) -> String { "folio.page.mentions.link.row.\(RowKey.make(block.text))" }

  static func mention(_ page: PageID, _ place: Backlink.Place) -> String {
    switch place {
    case .block(let block): "folio.page.mentions.place.row.\(RowKey.make(block.text))"
    case .cell(let property, _): "folio.page.mentions.place.row.\(RowKey.make(page.text)).\(RowKey.make(property.text))"
    }
  }
}
