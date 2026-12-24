import ShadowCore

/// What an export needs to know of its files while it looks for what a format cannot say.
struct ExportReach: Sendable {
  enum Medium: Sendable {
    case markdown
    case html
    case csv
    case print
  }

  let medium: Medium
  /// Whether a page has a place a link can lead to.
  let hasPage: @Sendable (PageID) -> Bool
  /// Whether a link can lead to a block of a page and not only to the page.
  let hasAnchor: @Sendable (PageID, BlockID) -> Bool
}

/// What a page has that a format does not say.
struct ExportScan {
  private(set) var found: [ExportWarning.Code: Int] = [:]
  private let reach: ExportReach
  private let views: [ExportContent.ViewKey: ExportView]

  init(_ shown: ShownBlocks, in content: ExportContent, _ reach: ExportReach) {
    self.reach = reach
    views = content.views
    if reach.medium == .markdown { found[.syncedBlocks] = shown.copies }
    found[.emptySyncedBlocks] = shown.empty
    shown.branches.visit { look(at: $0) }
  }

  func report(on page: PageID, to report: inout ExportReport) { for (code, count) in found { report.add(code, count, on: page) } }

  private mutating func note(_ code: ExportWarning.Code, _ count: Int = 1) { found[code, default: 0] += count }

  private mutating func look(at block: Block) {
    let attributes = block.attributes
    let isMarkdown = reach.medium == .markdown
    switch block.type.known {
    case nil: note(.newerContent)
    case .conditional: note(.conditionalBlocks)
    case .databaseView:
      guard let view = block.viewKey.flatMap({ views[$0] }) else { return note(.linksOutside) }
      if isMarkdown || !view.isPlain { note(.databaseViews) }
      if !reach.hasPage(view.database) { note(.linksOutside) }
      if view.total > view.rows.count { note(.shortenedTables) }
    case .image: if isMarkdown, attributes.widthPermille != nil { note(.pictureSizes) }
    case .table:
      let hasWidths = reach.medium != .print && attributes.tableColumns.contains { $0.width != nil }
      if hasWidths || (isMarkdown && attributes.hasHeaderColumn) { note(.tableLooks) }
    case .callout:
      switch attributes.icon {
      case .symbol: if reach.medium != .print { note(.icons) }
      case .image: if isMarkdown { note(.icons) }
      case .unsupported: note(.icons)
      case .emoji, nil: break
      }
    case .pageLink: if attributes.page.map({ !reach.hasPage($0) }) ?? true { note(.linksOutside) }
    default: break
    }
    if isMarkdown {
      if [.code, .table, .bookmark].contains(block.type.known), !attributes.caption.isBlank { note(.captions) }
      if attributes.color != nil, block.type != .callout { note(.colors) }
    }
    for text in block.texts { look(at: text) }
  }

  private mutating func look(at text: RichText) {
    for span in text.spans where span.style != .plain {
      if reach.medium == .markdown, span.style.color != nil || (span.style.highlight ?? .yellow) != .yellow { note(.colors) }
      switch span.style.target {
      case .page(let page): if !reach.hasPage(page) { note(.linksOutside) }
      case .block(let page, let block): if !reach.hasPage(page) { note(.linksOutside) } else if !reach.hasAnchor(page, block) { note(.blockLinks) }
      case .date: if reach.medium == .markdown { note(.dates) }
      case .url, nil: break
      }
    }
  }
}
