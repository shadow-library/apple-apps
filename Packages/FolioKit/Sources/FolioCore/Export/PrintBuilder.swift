import Foundation
import ShadowCore

/// Makes a `PrintDocument` from the pages of an export.
struct PrintBuilder {
  /// A stored width is whatever another device wrote.
  private static let widestColumn = 4096

  private let content: ExportContent
  private let words: ExportWords
  private let context: DatabaseContext
  private let options: ExportOptions
  private let values: ExportValues
  private let dates: ValueText
  /// The pages that are drawn: all but rows that are only a line of a table.
  private let drawn: Set<PageID>
  /// The blocks that are drawn with an anchor.
  private let anchors: Set<BlockID>

  private var used = Set<BlockID>()
  private var count = 0
  /// The headings of the page being made, for a table of contents within it.
  private var headings = [PrintEntry]()

  static func document(_ content: ExportContent, title: String, words: ExportWords, context: DatabaseContext, options: ExportOptions) throws -> PrintDocument {
    let drawn = Set(content.order.filter { !content.isPlainRow($0, .print) })
    var anchors = Set<BlockID>()
    for id in content.order { content.shown(on: id).branches.visit { if isDrawn($0, content) { anchors.insert($0.id) } } }
    let anchored = anchors
    var builder = PrintBuilder(content, words, context, options, drawn: drawn, anchors: anchors)
    let reach = ExportReach(medium: .print, hasPage: { drawn.contains($0) }, hasAnchor: { anchored.contains($1) })

    var report = ExportReport()
    let pictures = content.files(for: .print, hasProperties: options.includesProperties).wanted
    if !options.includesAttachments { report.add(.attachmentsLeftOut, pictures.count) }
    report.add(.templatesLeftOut, content.templates)
    report.add(.trashLeftOut, content.trashed)
    var pages = [PrintPage]()
    var contents = [PrintEntry]()
    var depths = [PageID: Int]()
    for id in content.order where drawn.contains(id) {
      try Task.checkCancellation()
      guard let page = content.pages[id] else { continue }
      let shown = content.shown(on: id)
      let depth = content.isRoot(id) ? 0 : page.record.place.container.parent.flatMap { depths[$0] }.map { $0 + 1 } ?? 0
      depths[id] = depth
      builder.headings = builder.entries(of: shown.branches)
      pages.append(builder.page(page, shown, depth: depth))
      if drawn.count > 1 { contents.append(PrintEntry(title: words.title(page.record.title), depth: depth, isPage: true, place: .page(id))) }
      let inset = drawn.count > 1 ? depth + 1 : 0
      contents += builder.headings.map { PrintEntry(title: $0.title, depth: $0.depth + inset, isPage: false, place: $0.place) }

      ExportScan(shown, in: content, reach).report(on: id, to: &report)
      if page.record.variant.known == nil { report.add(.newerContent, on: id) }
      if let table = content.tables[id] {
        report.add(table, .print, in: content, on: id)
        if table.database.hasSavedViews { report.add(.savedViews, on: id) }
        if table.rows.count > options.rowLimit { report.add(.shortenedTables, on: id) }
      } else if options.includesProperties, case .database(let database) = page.record.place.container, let table = content.distantTables[database] {
        report.add(table, .print, in: content, of: id, on: id)
      }
    }
    return PrintDocument(
      title: title, language: context.locale.language.languageCode?.identifier, pages: pages, contents: contents, pictures: options.includesAttachments ? pictures : [],
      warnings: report.warnings(in: content, kept: []))
  }

  private init(_ content: ExportContent, _ words: ExportWords, _ context: DatabaseContext, _ options: ExportOptions, drawn: Set<PageID>, anchors: Set<BlockID>) {
    self.content = content
    self.words = words
    self.context = context
    self.options = options
    self.drawn = drawn
    self.anchors = anchors
    values = ExportValues(isColored: true, locale: context.locale, words: words, hasPage: { drawn.contains($0) }, file: { _ in nil })
    dates = ValueText(names: ValueNames(), locale: context.locale)
  }

  /// Whether a block leaves something on the paper that a link can lead to.
  private static func isDrawn(_ block: Block, _ content: ExportContent) -> Bool {
    let attributes = block.attributes
    switch block.type.known {
    case .column, .tableRow, .conditional, .synced: return false
    case .image, .file: return attributes.file != nil || !attributes.caption.isBlank
    case .bookmark: return !words(of: attributes).isBlank
    case .pageLink: return attributes.page.map { content.pages[$0] != nil || content.outside[$0] != nil } ?? false
    case .databaseView: return block.viewKey.map { content.views[$0] != nil } ?? false
    case .table: return !attributes.tableColumns.isEmpty
    case nil: return !block.text.isBlank
    default: return true
    }
  }

  // Pages.

  private mutating func page(_ page: ExportPage, _ shown: ShownBlocks, depth: Int) -> PrintPage {
    let record = page.record
    let hasProperties = options.includesProperties
    var blocks = blocks(shown.branches)
    if let table = content.tables[record.id] { blocks.append(database(table)) }
    var properties = [PrintPage.Property]()
    if hasProperties, let table = content.table(of: record.id) {
      for field in table.properties {
        guard case .property(let id) = field.key else { continue }
        let text = text(values.text(table.value(field.key, of: record.id), in: field, table.lookup, stored: table.cells[record.id]?[id]))
        if !text.isEmpty { properties.append(PrintPage.Property(name: field.name, value: text)) }
      }
    }
    return PrintPage(
      id: record.id, title: words.title(record.title), depth: depth, icon: hasProperties ? record.icon : nil, cover: hasProperties ? record.cover : nil,
      summary: hasProperties ? record.summary : "", tags: hasProperties ? page.tags.compactMap { content.tags[$0] } : [], properties: properties,
      created: hasProperties ? dates.string(for: context.date(ofMillis: record.createdAt)) : "",
      edited: hasProperties ? dates.string(for: context.date(ofMillis: record.editedAt)) : "", font: record.layout.font, usesSmallText: record.layout.usesSmallText,
      blocks: blocks)
  }

  /// The headings a page shows, each once.
  private func entries(of branches: [BlockBranch]) -> [PrintEntry] {
    var entries = [PrintEntry]()
    var seen = used
    var open = [Int]()
    branches.visit { block in
      guard let level = block.type.known?.headingLevel, !block.text.isBlank, seen.insert(block.id).inserted else { return }
      while let last = open.last, last >= level { open.removeLast() }
      let title = content.plain(block.text, words).split(whereSeparator: \.isWhitespace).joined(separator: " ")
      entries.append(PrintEntry(title: title, depth: open.count, isPage: false, place: .block(block.id)))
      open.append(level)
    }
    return entries
  }

  // Blocks.

  private struct Depth {
    var indent = 0
    var bullets = 0
    var numbers = 0
  }

  private mutating func blocks(_ branches: [BlockBranch]) -> [PrintBlock] {
    var blocks = [PrintBlock]()
    add(branches, Depth(), to: &blocks)
    // Nothing follows the last one.
    if let last = blocks.last, last.keepsWithNext {
      blocks[blocks.count - 1] = PrintBlock(id: last.id, anchor: last.anchor, indent: last.indent, color: last.color, keepsWithNext: false, content: last.content)
    }
    return blocks
  }

  private mutating func add(_ branches: [BlockBranch], _ depth: Depth, to blocks: inout [PrintBlock]) {
    var ordinal = 0
    for branch in branches {
      let block = branch.block
      ordinal = block.type == .numbered ? ordinal + 1 : 0
      var inner = depth
      inner.indent += 1
      switch block.type.known {
      case .conditional, .column, .synced:
        add(branch.children, depth, to: &blocks)
        continue
      case .bulleted: inner.bullets += 1
      case .numbered: inner.numbers += 1
      case .databaseView:
        guard let view = block.viewKey.flatMap({ content.views[$0] }) else { continue }
        blocks.append(make(block, .pageLink(title: words.title(view.title), icon: nil, link: link(to: view.database)), depth, keepsWithNext: true))
        blocks.append(make(nil, .table(table(view)), depth))
        continue
      default: break
      }
      guard Self.isDrawn(block, content) else {
        add(branch.children, depth, to: &blocks)
        continue
      }
      let id = next()
      guard let (content, holdsChildren) = content(of: branch, depth, ordinal) else { continue }
      let hasNested = !holdsChildren && !branch.children.isEmpty
      blocks.append(make(block, content, depth, id: id, keepsWithNext: block.type.known?.isHeading ?? false || (block.type == .toggle && hasNested)))
      if hasNested { add(branch.children, inner, to: &blocks) }
    }
  }

  private mutating func next() -> Int {
    count += 1
    return count
  }

  private mutating func make(_ block: Block?, _ content: PrintBlock.Content, _ depth: Depth, id: Int? = nil, keepsWithNext: Bool = false) -> PrintBlock {
    let color = block?.type.known == .callout ? nil : block?.attributes.color
    return PrintBlock(
      id: id ?? next(), anchor: block.flatMap { used.insert($0.id).inserted ? $0.id : nil }, indent: depth.indent, color: color, keepsWithNext: keepsWithNext, content: content)
  }

  /// Nil for a block that leaves nothing on the paper.
  private mutating func content(of branch: BlockBranch, _ depth: Depth, _ ordinal: Int) -> (PrintBlock.Content, holdsChildren: Bool)? {
    let block = branch.block
    let attributes = block.attributes
    switch block.type.known {
    case .heading1, .heading2, .heading3: return (.heading(text(block.text), level: block.type.known?.headingLevel ?? 1), false)
    case .bulleted: return (.item(text(block.text), .bullet(level: depth.bullets)), false)
    case .numbered: return (.item(text(block.text), .number(ListNumber.text(ordinal, depth: depth.numbers))), false)
    case .todo: return (.item(text(block.text), .checkbox(isOn: block.isChecked)), false)
    case .toggle: return (.item(text(block.text), .toggle), false)
    case .quote: return (.quote(text(block.text), blocks(branch.children)), true)
    case .callout: return (.callout(text(block.text), icon: attributes.icon, color: attributes.color, blocks(branch.children)), true)
    case .code: return (.code(block.text.plain.withPlainBreaks, language: attributes.language, caption: text(attributes.caption)), false)
    case .divider: return (.divider, false)
    case .image, .file:
      guard let file = attributes.file else { return (.paragraph(text(attributes.caption)), false) }
      guard block.type == .image, options.includesAttachments else { return (.file(file, caption: text(attributes.caption)), false) }
      let width = attributes.widthPermille.map { min(max($0, 1), 1000) }
      return (
        .picture(file, width: width, alignment: attributes.alignment, caption: text(attributes.caption), link: attributes.url.flatMap(Self.link)), false
      )
    case .bookmark:
      guard let url = attributes.url, Self.link(url) != nil else { return (.paragraph(text(Self.words(of: attributes))), false) }
      return (.bookmark(url: url, title: attributes.linkTitle ?? "", summary: attributes.linkSummary ?? "", caption: text(attributes.caption)), false)
    case .pageLink:
      guard let page = attributes.page else { return nil }
      let title = content.pages[page]?.record.title ?? content.outside[page] ?? ""
      return (.pageLink(title: words.title(title), icon: content.pages[page]?.record.icon, link: link(to: page)), false)
    case .table: return (.table(table(branch)), true)
    case .columns: return (.columns(columns(branch)), true)
    case .contents: return (.contents(headings), false)
    case .paragraph, nil: return (.paragraph(text(block.text)), false)
    case .databaseView, .synced, .conditional, .column, .tableRow: return nil
    }
  }

  /// What a bookmark says without its card.
  private static func words(of bookmark: BlockAttributes) -> RichText {
    let title = [bookmark.linkTitle, bookmark.url].compactMap(\.self).first { !$0.isEmpty } ?? ""
    return RichText([InlineSpan(title), InlineSpan(title.isEmpty || bookmark.caption.isBlank ? "" : "\n")] + bookmark.caption.spans)
  }

  private mutating func columns(_ branch: BlockBranch) -> [PrintColumn] {
    let columns = branch.children
    let shares = Self.shares(columns.map(\.block.attributes.columnPermille))
    return zip(columns, shares).map { column, share in PrintColumn(share: share, blocks: blocks(column.block.type == .column ? column.children : [column])) }
  }

  /// Columns without a share divide what the others leave, and all of them together fill the row.
  static func shares(_ asked: [Int?]) -> [Int] {
    guard !asked.isEmpty else { return [] }
    let asked = asked.map { $0.map { min(max($0, 1), 1000) } }
    let known = asked.compactMap(\.self).reduce(0, +)
    let open = asked.count { $0 == nil }
    let rest = open > 0 ? max((1000 - known) / open, 1000 / (2 * asked.count)) : 0
    let wanted = asked.map { $0 ?? max(rest, 1) }
    let total = wanted.reduce(0, +)
    var shares = wanted.map { $0 * 1000 / total }
    for index in 0..<(1000 - shares.reduce(0, +)) { shares[index % shares.count] += 1 }
    return shares
  }

  // Tables.

  private func table(_ branch: BlockBranch) -> PrintTable {
    let attributes = branch.block.attributes
    let columns = attributes.tableColumns
    var rows = branch.children.filter { $0.block.type == .tableRow }.map { row in
      let cells = row.block.attributes.cells
      return columns.map { text(cells[$0.id] ?? .empty) }
    }
    let header = attributes.hasHeaderRow && !rows.isEmpty ? rows.removeFirst() : nil
    return PrintTable(
      columns: columns.map { PrintTable.Column(width: $0.width.map { min(max($0, 1), Self.widestColumn) }, isNumber: false) }, header: header,
      hasHeaderColumn: attributes.hasHeaderColumn, rows: rows,
      caption: text(attributes.caption), note: nil)
  }

  private func table(_ view: ExportView) -> PrintTable {
    table(view.fields, view.rows.map { row in ExportTableRow(page: row.id, title: row.title, value: { row[$0] }, stored: { _ in nil }) }, view.lookup, of: view.total)
  }

  private mutating func database(_ table: ExportTable) -> PrintBlock {
    let hasTags = table.rows.contains { !(content.pages[$0]?.tags.isEmpty ?? true) }
    let fields = [DatabaseField(.title)] + table.properties + (hasTags ? [DatabaseField(.tags)] : [])
    let rows = content.rows(of: table)
    return make(nil, .table(self.table(fields, rows.prefix(max(options.rowLimit, 1)), table.lookup, of: rows.count)), Depth())
  }

  private func table(_ fields: [DatabaseField], _ rows: some Collection<ExportTableRow>, _ lookup: DatabaseLookup, of total: Int) -> PrintTable {
    PrintTable(
      columns: fields.map { PrintTable.Column(width: $0.width, isNumber: $0.shape == .number) }, header: fields.map { PrintText(spans: [PrintText.Span(values.name(of: $0))]) },
      hasHeaderColumn: fields.first?.key == .title, rows: rows.map { values.cells($0, fields, lookup).map(text) }, caption: .empty,
      note: total > rows.count ? words.rows(rows.count, total) : nil)
  }

  // Text.

  private func text(_ text: RichText) -> PrintText {
    PrintText(
      spans: text.spans.map { span in
        let style = span.style
        var words = span.text
        var link: PrintLink?
        switch style.target {
        case .url(let address): link = Self.link(address)
        case .page(let page):
          words = title(of: page) ?? words
          link = self.link(to: page)
        case .block(let page, let block):
          words = title(of: page) ?? words
          link = anchors.contains(block) && drawn.contains(page) ? .place(.block(block)) : self.link(to: page)
        case .date(let date): words = dates.string(for: date)
        case nil: break
        }
        return PrintText.Span(text: words.withPlainBreaks, marks: style.marks, color: style.color, highlight: style.highlight, link: link)
      })
  }

  private func title(of page: PageID) -> String? { (content.pages[page]?.record.title ?? content.outside[page]).map(words.title) }

  private func link(to page: PageID) -> PrintLink? { drawn.contains(page) ? .place(.page(page)) : nil }

  private static func link(_ address: String) -> PrintLink? { MarkupAddress.scheme(of: address) != nil && MarkupAddress.isAllowed(address) ? .address(address) : nil }
}

extension PrintText.Span {
  init(_ text: String) { self.init(text: text, marks: [], color: nil, highlight: nil, link: nil) }
}
