import Foundation
import ShadowCore

/// A page for each page and a table for each database, in folders that mirror which is inside which, and the records that bring an import back to all of it.
struct MarkdownExport: Sendable {
  let content: ExportContent
  let paths: ExportPaths
  let files: ExportFiles
  let words: ExportWords
  let context: DatabaseContext
  /// Whether icons, tags, times and values stand at the top of each page.
  let hasProperties: Bool

  /// What leads to the headings that links point to, by page.
  private let slugs: [PageID: [BlockID: String]]
  private let keys: [PageID: [String]]

  init(_ content: ExportContent, _ paths: ExportPaths, _ files: ExportFiles, _ words: ExportWords, _ context: DatabaseContext, hasProperties: Bool) {
    self.content = content
    self.paths = paths
    self.files = files
    self.words = words
    self.context = context
    self.hasProperties = hasProperties
    keys = content.tables.merging(content.distantTables) { first, _ in first }.mapValues { Self.keys(of: Array($0.properties)) }
    var slugs = [PageID: [BlockID: String]]()
    for page in content.anchors.keys where paths[page]?.file != nil {
      var taken = HeadingSlugs()
      if let title = content.pages[page]?.record.title, !title.isEmpty { _ = taken.next(title) }
      content.shown(on: page).branches.visit { block in
        guard block.type.known?.isHeading ?? false, !block.text.isBlank else { return }
        let slug = taken.next(content.plain(block.text, words))
        if slugs[page]?[block.id] == nil { slugs[page, default: [:]][block.id] = slug }
      }
    }
    self.slugs = slugs
  }

  var reach: ExportReach {
    let (paths, slugs) = (paths, slugs)
    return ExportReach(medium: .markdown, hasPage: { paths[$0] != nil }, hasAnchor: { slugs[$0]?[$1] != nil })
  }

  // Pages.

  func text(of id: PageID, _ shown: ShownBlocks) -> String {
    guard let page = content.pages[id], let path = paths[id]?.file else { return "" }
    var options = MarkdownWriter.Options()
    options.title = page.record.title
    if hasProperties { options.frontMatter = frontMatter(of: page) }
    options.links = links(from: path)
    return MarkdownWriter.text(of: shown.branches, options: options)
  }

  private func links(from path: String) -> MarkupLinks {
    let (content, paths, files, words, slugs) = (content, paths, files, words, slugs)
    let dates = ValueText(names: ValueNames(), locale: context.locale)
    let values = ExportValues(
      isColored: false, locale: context.locale, words: words, hasPage: { paths[$0] != nil }, file: { file in files.paths[file.blob].map { Self.address($0, from: path) } })
    return MarkupLinks(
      page: { page, block in
        guard let place = paths[page], let target = place.table ?? place.file ?? place.folder.map({ $0 + "/" }) else { return content.outsideLink(to: page, words) }
        let slug = block.flatMap { slugs[page]?[$0] }.map { "#" + MarkupAddress.encoded(path: $0) } ?? ""
        return MarkupLink(address: Self.address(target, from: path) + slug, title: words.title(content.pages[page]?.record.title ?? ""))
      },
      file: values.file, date: { date, _ in dates.string(for: date) },
      expansion: { block in
        guard let key = block.viewKey else { return nil }
        return content.views[key].map(values.blocks) ?? []
      })
  }

  private static func address(_ target: String, from path: String) -> String {
    MarkupAddress.encoded(path: ExportPaths.relative(target, from: path) + (target.hasSuffix("/") ? "/" : ""))
  }

  private func frontMatter(of page: ExportPage) -> [MarkupField] {
    let record = page.record
    var fields = [MarkupField("title", record.title)]
    if case .emoji(let icon) = record.icon { fields.append(MarkupField("icon", icon)) }
    let tags = page.tags.compactMap { content.tags[$0]?.name }.filter { !$0.allSatisfy(\.isWhitespace) }
    if !tags.isEmpty { fields.append(MarkupField("tags", tags, isList: true)) }
    fields.append(MarkupField("created", context.date(ofMillis: record.createdAt).text))
    fields.append(MarkupField("edited", context.date(ofMillis: record.editedAt).text))
    if !record.summary.isEmpty { fields.append(MarkupField("summary", record.summary)) }
    if case .database(let database) = record.place.container, let table = content.table(of: record.id) {
      for (key, field) in zip(keys[database] ?? [], table.properties) {
        let values = written(field, of: record.id, in: table)
        let isList = [.multiSelect, .files, .relation].contains(field.form.type)
        if !values.isEmpty { fields.append(MarkupField(key, values, isList: isList)) }
      }
    }
    return fields.map { MarkupField($0.name, $0.values.map(\.withoutControls), isList: $0.isList) }
  }

  /// The names of a database's properties in front matter, where each may stand only once, whatever its case.
  private static func keys(of properties: [DatabaseField]) -> [String] {
    var taken: Set<String> = ["title", "icon", "tags", "created", "edited", "summary"]
    return properties.map { field in
      let name = field.name.split(whereSeparator: \.isNewline).joined(separator: " ").withoutControls
      var key = name
      var number = 1
      while key.allSatisfy(\.isWhitespace) || !taken.insert(key.lowercased()).inserted {
        number += 1
        key = name + " \(number)"
      }
      return key
    }
  }

  // Reading back.

  /// Whether an import finds the page's blocks in its file just as they are. The file is read to tell, since nothing else knows for sure what Markdown can say.
  func isExact(_ id: PageID, _ text: String) -> Bool {
    // Blocks that others link to are needed under the ids those links have.
    guard let page = content.pages[id], let path = paths[id]?.file, content.anchors[id] == nil else { return false }
    let links = links(from: path)
    var targets = [String: InlineTarget]()
    var named = [String: FileReference]()
    var hasRelativeLinks = false
    page.blocks.branches.visit { block in
      for target in block.targets {
        switch target {
        case .page(let page): if let address = links.page(page, nil)?.address { targets[address] = target }
        case .block(let page, let block): if slugs[page]?[block] != nil, let address = links.page(page, block)?.address { targets[address] = target }
        case .url(let address): if MarkupAddress.scheme(of: address) == nil { hasRelativeLinks = true }
        case .date: break
        }
      }
      if let file = block.attributes.file, let path = files.paths[file.blob], let address = links.file(file) { named[address] = files.references[path] }
    }
    // An import can take an address without a scheme for one of the files.
    guard !hasRelativeLinks else { return false }
    let (found, attachments) = (targets, named)
    var options = MarkdownReader.Options()
    options.takesTitle = true
    options.resolver = MarkupResolver(target: { found[$0] }, file: { attachments[$0] })
    options.makeID = { ExportValues.made.uuid }
    guard let document = try? MarkdownReader.read(text, options: options) else { return false }
    return document.branches.map { Self.comparable($0) } == page.blocks.branches.map { Self.comparable($0) }
  }

  /// A block without what an import gives it anew: ids, and the words of a link to a page, which are always the page's title.
  private static func comparable(_ branch: BlockBranch, columns: [String: String] = [:]) -> BlockBranch {
    func comparable(_ text: RichText) -> RichText { RichText(text.spans.map { $0.style.isMention ? InlineSpan("page", $0.style) : $0 }) }
    var block = branch.block.copy(id: ExportValues.made)
    block.text = comparable(block.text)
    var columns = columns
    if !block.attributes.isEmpty {
      if !block.attributes.caption.isEmpty { block.attributes.caption = comparable(block.attributes.caption) }
      if block.type == .table {
        columns = Dictionary(block.attributes.tableColumns.enumerated().map { ($1.id, "c\($0)") }) { first, _ in first }
        block.attributes.tableColumns = block.attributes.tableColumns.map { TableColumn(id: columns[$0.id] ?? $0.id, width: $0.width) }
      } else if block.type == .tableRow {
        block.attributes.cells = Dictionary(block.attributes.cells.map { (columns[$0] ?? $0, comparable($1)) }) { first, _ in first }
      }
    }
    return BlockBranch(block, branch.children.map { Self.comparable($0, columns: columns) })
  }

  // Tables.

  /// What the files say for a cell, in a form an import reads back: a list for what can hold several. An attachment is named by its path from the root of the export.
  private func written(_ field: DatabaseField, of row: PageID, in table: ExportTable) -> [String] {
    let text = ValueText(table.lookup, form: .data, locale: context.locale)
    let value = table.value(field.key, of: row)
    let parts: [String] =
      switch value {
      case .options(let ids): ids.map { text.string(for: .options([$0])) }
      case .pages(let ids): ids.map { text.string(for: .pages([$0])) }
      case .files(let named): named.map { file in files.paths[file.blob].map { MarkupAddress.encoded(path: $0) } ?? file.name }
      default: [text.string(for: value, in: field)]
      }
    return parts.map(\.withPlainBreaks).filter { !$0.isEmpty }
  }

  /// The title, then every property in the owner's order. The rows are in their own order, those the database is sorted by hand with.
  func csv(of database: PageID) -> Data {
    guard let table = content.tables[database] else { return Data() }
    let head = [words.name] + table.properties.map(\.name)
    let rows = table.rows.map { row in
      [content.pages[row]?.record.title.withPlainBreaks ?? ""] + table.properties.map { written($0, of: row, in: table).joined(separator: ", ") }
    }
    return CSVWriter.data([head] + rows)
  }

  // Records.

  /// `digests` are those of the page files; `inexact` the pages whose blocks their file does not say all of.
  func records(_ digests: [PageID: String], blocks inexact: Set<PageID>) -> ExportSidecar {
    var used = Set<TagID>()
    let items = content.order.compactMap { id -> ExportSidecar.Item? in
      guard let page = content.pages[id] else { return nil }
      used.formUnion(page.tags)
      let place = paths[id]
      var record = page.record
      // Pages moved into one another by two devices have no outermost one but the one the export starts from.
      if content.isRoot(id), let parent = record.place.container.parent, content.pages[parent] != nil { record.place = PagePlace(.workspace, rank: .first) }
      var item = ExportSidecar.Item(
        record, path: place?.file, folder: place?.folder, table: place?.table, tags: page.tags, digest: digests[id], database: content.tables[id]?.database)
      if inexact.contains(id) { item.blocks = page.blocks.branches }
      if let table = content.table(of: id) {
        item.cells = table.cells[id] ?? [:]
        for field in table.properties {
          guard case .property(let property) = field.key else { continue }
          let values = written(field, of: id, in: table)
          if !values.isEmpty { item.written[property] = values.joined(separator: ", ") }
        }
      }
      return item
    }
    return ExportSidecar(roots: content.roots, items: items, tags: used.sorted().compactMap { content.tags[$0] }, files: files.references)
  }
}

extension ExportContent {
  /// A page that is not in the export keeps the name it has now, or the words it was named with when it is in the trash or gone.
  func outsideLink(to page: PageID, _ words: ExportWords) -> MarkupLink { MarkupLink(title: outside[page].map(words.title)) }

  /// A text without its styles, with pages named as they are now.
  func plain(_ text: RichText, _ words: ExportWords) -> String {
    text.spans.map { span in
      switch span.style.target {
      case .page(let page), .block(let page, _): (pages[page]?.record.title ?? outside[page]).map(words.title) ?? span.text
      case .url, .date, nil: span.text
      }
    }.joined()
  }
}

extension String {
  /// A text without the characters that no line shows and that front matter must not have, or other programs refuse all of it.
  fileprivate var withoutControls: String {
    guard utf8.contains(where: { $0 < 0x20 || $0 == 0x7F || $0 == 0xC2 }) else { return self }
    return String(String.UnicodeScalarView(withPlainBreaks.unicodeScalars.filter { $0.properties.generalCategory != .control || $0 == "\n" || $0 == "\t" }))
  }
}

/// What a link has after `#` to lead to a heading, made as GitHub and most programs that show Markdown make it.
struct HeadingSlugs {
  private var taken: [String: Int] = [:]

  mutating func next(_ heading: String) -> String {
    let base = Self.slug(heading)
    var slug = base
    var number = taken[base] ?? 0
    while taken[slug] != nil {
      number += 1
      slug = base + "-\(number)"
    }
    taken[base] = number
    taken[slug] = taken[slug] ?? 0
    return slug
  }

  private static func slug(_ heading: String) -> String {
    var slug = String.UnicodeScalarView()
    for scalar in heading.trimmingCharacters(in: .whitespacesAndNewlines).lowercased().unicodeScalars {
      switch scalar.properties.generalCategory {
      case .uppercaseLetter, .lowercaseLetter, .titlecaseLetter, .modifierLetter, .otherLetter, .nonspacingMark, .spacingMark, .enclosingMark, .decimalNumber, .letterNumber,
        .connectorPunctuation:
        slug.append(scalar)
      default: if scalar == "-" { slug.append(scalar) } else if scalar.properties.isWhitespace { slug.append("-") }
      }
    }
    return String(slug)
  }
}
