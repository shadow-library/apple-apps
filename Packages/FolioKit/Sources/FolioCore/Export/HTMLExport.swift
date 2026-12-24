import Foundation
import ShadowCore

/// A website in a folder: a page for each page, a table with all rows for each database, and an index with the tree. It needs no server, no network and no script.
struct HTMLExport: Sendable {
  let content: ExportContent
  let paths: ExportPaths
  let files: ExportFiles
  let words: ExportWords
  let context: DatabaseContext
  let hasProperties: Bool
  /// One page that stands on its own, with its looks inside it and no way to an index.
  let isSingle: Bool
  /// The export's own name.
  let title: String

  /// The `meta` elements an import of the site reads: what only the index has, and one for each tag of a page.
  static let indexMark = "folio-index"
  static let tagMark = "article:tag"

  /// The index goes no deeper; what is further inside is listed at this level.
  private static let deepest = 24

  static let stylesheet =
    HTMLWriter.stylesheet + """
      nav.breadcrumb { max-width: 46rem; margin: 0 auto; padding: 1rem 1.25rem 0; color: var(--quiet); font-size: 0.875rem; overflow-wrap: break-word; }
      @media print { nav.breadcrumb { display: none; } }

      """

  var reach: ExportReach {
    let (content, paths) = (content, paths)
    return ExportReach(
      medium: .html, hasPage: { paths[$0] != nil }, hasAnchor: { content.pages[$0]?.blocks.contains($1) ?? false })
  }

  // Pages.

  func text(of id: PageID, _ shown: ShownBlocks) -> String {
    guard let page = content.pages[id], let path = paths[id]?.file else { return "" }
    let values = values(from: path)
    var options = options(from: path, titled: words.title(page.record.title), values)
    options.anchors = content.anchors[id] ?? []
    if hasProperties {
      options.icon = page.record.icon
      if case .image(let file, _) = page.record.cover { options.cover = file }
      options.summary = page.record.summary
      options.meta = [
        MarkupField("created", context.date(ofMillis: page.record.createdAt).text), MarkupField("edited", context.date(ofMillis: page.record.editedAt).text),
      ]
      options.meta += page.tags.compactMap { content.tags[$0] }.map { MarkupField(Self.tagMark, $0.name) }
      options.properties = properties(of: page, values)
    }
    var branches = shown.branches
    if let table = content.tables[id] { branches.append(self.table(table, values)) }
    let text = HTMLWriter.document(branches, options: options).withoutZeros
    guard !isSingle, let start = text.range(of: "<body>\n"), let end = text.range(of: "</main>\n", options: .backwards) else { return text }
    return text[..<start.upperBound] + breadcrumb(of: page, from: path) + text[start.upperBound..<end.lowerBound] + subpages(of: page, linkedFrom: shown, from: path)
      + text[end.lowerBound...]
  }

  func index() -> String {
    var list = FlatBranches()
    var depths = [PageID: Int]()
    for id in content.order {
      guard let page = content.pages[id] else { continue }
      let parent = content.isRoot(id) ? nil : page.record.place.container.parent
      // Rows are listed in their database, and what is inside a row in the row's own page.
      if let parent, depths[parent] == nil { continue }
      if case .database = page.record.place.container, parent != nil { continue }
      let depth = parent.flatMap { depths[$0] }.map { min($0 + 1, Self.deepest) } ?? 0
      depths[id] = depth
      list.entries.append(FlatBranches.Entry(depth: depth, block: ExportValues.block(.bulleted, entry(for: page))))
    }
    var options = options(from: ExportPaths.index, titled: title, values(from: ExportPaths.index))
    options.meta = [MarkupField(Self.indexMark, title)]
    return HTMLWriter.document(list.branches, options: options).withoutZeros
  }

  private func options(from path: String, titled title: String, _ values: ExportValues) -> HTMLWriter.Options {
    let (content, paths, words) = (content, paths, words)
    let dates = ValueText(names: ValueNames(), locale: context.locale)
    var options = HTMLWriter.Options()
    options.title = title
    options.language = context.locale.language.languageCode?.identifier
    options.style = isSingle ? .embedded : .linked(Self.address(ExportPaths.stylesheet, from: path))
    options.links = MarkupLinks(
      page: { page, block in
        guard let target = paths[page]?.file else { return content.outsideLink(to: page, words) }
        let anchor = block.flatMap { block in content.pages[page]?.blocks.contains(block) ?? false ? "#" + HTMLWriter.anchor(of: block) : nil } ?? ""
        return MarkupLink(address: Self.address(target, from: path) + anchor, title: words.title(content.pages[page]?.record.title ?? ""))
      },
      file: values.file, date: { date, _ in dates.string(for: date) },
      expansion: { block in
        guard let key = block.viewKey else { return nil }
        return content.views[key].map(values.blocks) ?? []
      })
    return options
  }

  private func values(from path: String) -> ExportValues {
    let (paths, files) = (paths, files)
    return ExportValues(
      isColored: true, locale: context.locale, words: words, hasPage: { paths[$0] != nil }, file: { file in files.paths[file.blob].map { Self.address($0, from: path) } })
  }

  private static func address(_ target: String, from path: String) -> String { MarkupAddress.encoded(path: ExportPaths.relative(target, from: path)) }

  // Parts of a page.

  private func table(_ table: ExportTable, _ values: ExportValues) -> BlockBranch {
    let hasTags = table.rows.contains { !(content.pages[$0]?.tags.isEmpty ?? true) }
    let fields = [DatabaseField(.title)] + table.properties + (hasTags ? [DatabaseField(.tags)] : [])
    return values.table(fields, content.rows(of: table), table.lookup)
  }

  private func properties(of page: ExportPage, _ values: ExportValues) -> HTMLTable? {
    var columns = [HTMLTable.Column]()
    var cells = [HTMLCell]()
    let tags = page.tags.compactMap { content.tags[$0] }
    if !tags.isEmpty {
      columns.append(HTMLTable.Column(name: words.tags, type: .multiSelect))
      cells.append(HTMLCell(text: RichText(tags.map(\.name).joined(separator: ", ")), options: tags.map { HTMLCell.Option(name: $0.name, color: $0.color) }))
    }
    if let table = content.table(of: page.record.id) {
      for field in table.properties {
        guard case .property(let id) = field.key else { continue }
        let value = table.value(field.key, of: page.record.id)
        let text = values.text(value, in: field, table.lookup, stored: table.cells[page.record.id]?[id])
        columns.append(HTMLTable.Column(name: field.name, type: field.form.type))
        switch value {
        case .options(let ids):
          cells.append(HTMLCell(text: text, options: ids.compactMap(table.lookup.option).map { HTMLCell.Option(name: $0.name, color: $0.color) }))
        case .flag(let isOn): cells.append(HTMLCell(text: text, isChecked: isOn))
        default: cells.append(HTMLCell(text: text))
        }
      }
    }
    return columns.isEmpty ? nil : HTMLTable(role: .properties, columns: columns, rows: [cells])
  }

  /// The pages inside a page that its text does not lead to by itself. They are no part of the text, which `nav` says to other programs and to an import.
  private func subpages(of page: ExportPage, linkedFrom shown: ShownBlocks, from path: String) -> String {
    var named = Set<PageID>()
    shown.branches.visit { block in for case .page(let page) in block.targets { named.insert(page) } }
    let rest = page.children.filter { !named.contains($0) }.compactMap { content.pages[$0] }.filter { child in
      if case .database = child.record.place.container { false } else { true }
    }
    guard !rest.isEmpty else { return "" }
    let items = rest.compactMap { child in paths[child.record.id]?.file.map { "<li>" + icon(of: child) + Self.link($0, from: path, words.title(child.record.title)) + "</li>\n" } }
    let head = shown.branches.isEmpty ? "" : "<hr>\n<p><strong>" + HTMLEscape.text(words.pages) + "</strong></p>\n"
    return "<nav class=\"subpages\" aria-label=\"" + HTMLEscape.attribute(words.pages) + "\">\n" + head + "<ul>\n" + items.joined() + "</ul>\n</nav>\n"
  }

  private func icon(of page: ExportPage) -> String {
    if hasProperties, case .emoji(let icon) = page.record.icon { HTMLEscape.text(icon) + " " } else { "" }
  }

  private func entry(for page: ExportPage) -> RichText {
    var spans = [InlineSpan(words.title(page.record.title), InlineStyle(target: .page(page.record.id)))]
    if hasProperties, case .emoji(let icon) = page.record.icon { spans.insert(InlineSpan(icon + " "), at: 0) }
    return RichText(spans)
  }

  /// The way back to the index through the pages this one is inside.
  private func breadcrumb(of page: ExportPage, from path: String) -> String {
    var steps = [String]()
    var seen: Set<PageID> = [page.record.id]
    var next = content.isRoot(page.record.id) ? nil : page.record.place.container.parent
    while let id = next, seen.insert(id).inserted, let outer = content.pages[id] {
      if let target = paths[id]?.file { steps.insert(Self.link(target, from: path, words.title(outer.record.title)), at: 0) }
      next = content.isRoot(id) ? nil : outer.record.place.container.parent
    }
    steps.insert(Self.link(ExportPaths.index, from: path, title), at: 0)
    return "<nav class=\"breadcrumb\" aria-label=\"" + HTMLEscape.attribute(words.pages) + "\">" + steps.joined(separator: " / ") + "</nav>\n"
  }

  private static func link(_ target: String, from path: String, _ title: String) -> String {
    "<a href=\"" + HTMLEscape.attribute(address(target, from: path)) + "\">" + HTMLEscape.text(title) + "</a>"
  }
}
