import Foundation

/// Writes blocks as HTML: a page that stands on its own, or a piece for the clipboard. Everything the owner wrote is escaped, and nothing is loaded from elsewhere
/// but the files and pages the caller names.
public enum HTMLWriter {
  public enum Style: Hashable, Sendable {
    /// `HTMLWriter.stylesheet` within the page.
    case embedded
    /// The address of a file that holds `HTMLWriter.stylesheet`, for many pages that share it.
    case linked(String)
  }

  public struct Options: Sendable {
    public var title: String?
    public var icon: PageIcon?
    public var cover: FileReference?
    public var summary: String?
    /// The language of the text, such as `en`; screen readers choose their voice by it.
    public var language: String?
    public var meta = [MarkupField]()
    /// The page's properties, a column for each and one row, as `HTMLReader` gives them.
    public var properties: HTMLTable?
    public var links = MarkupLinks()
    public var style = Style.embedded
    /// Blocks that links from elsewhere point at, which get `anchor(of:)` as their id. Headings always do.
    public var anchors = Set<BlockID>()

    public init() {}
  }

  public static func document(_ branches: [BlockBranch], options: Options = Options()) -> String {
    var writer = HTMLBlockWriter(options, isFragment: false, headings: HTMLBlockWriter.headings(in: branches, options.links))
    writer.write(page: branches)
    return writer.text
  }

  /// A piece of HTML for the clipboard, with colors written so that programs without our stylesheet show them.
  public static func fragment(_ branches: [BlockBranch], links: MarkupLinks = MarkupLinks()) -> String {
    var options = Options()
    options.links = links
    var writer = HTMLBlockWriter(options, isFragment: true, headings: [])
    writer.write(fragment: branches)
    return writer.text
  }

  /// What a link to a block has after the `#`.
  public static func anchor(of block: BlockID) -> String { "block-" + block.text }
}

struct HTMLBlockWriter {
  struct Heading {
    let id: BlockID
    let level: Int
    let text: RichText
  }

  private static let deepestExpansion = 4

  private let options: HTMLWriter.Options
  private let isFragment: Bool
  private let headings: [Heading]
  private(set) var text = ""
  /// The list the last block was an item of.
  private var list: BlockType?
  private var expanding = [BlockID]()
  private var anchored = Set<BlockID>()

  init(_ options: HTMLWriter.Options, isFragment: Bool, headings: [Heading]) {
    self.options = options
    self.isFragment = isFragment
    self.headings = headings
  }

  private var links: MarkupLinks { options.links }
  private var hasTitle: Bool { !(options.title ?? "").isEmpty }

  static func headings(in branches: [BlockBranch], _ links: MarkupLinks) -> [Heading] {
    var headings = [Heading]()
    func visit(_ branches: [BlockBranch], _ expanding: [BlockID]) {
      for branch in branches {
        if let level = branch.block.type.known?.headingLevel, !branch.block.text.isBlank { headings.append(Heading(id: branch.block.id, level: level, text: branch.block.text)) }
        if branch.block.type == .synced, !expanding.contains(branch.block.id), expanding.count < deepestExpansion, let blocks = links.expansion(branch.block) {
          visit(blocks, expanding + [branch.block.id])
        } else {
          visit(branch.children, expanding)
        }
      }
    }
    visit(branches, [])
    return headings
  }

  // The page.

  mutating func write(page branches: [BlockBranch]) {
    text = "<!DOCTYPE html>\n<html\(options.language.map { " lang=\"" + HTMLEscape.attribute($0) + "\"" } ?? "")>\n<head>\n<meta charset=\"utf-8\">\n"
    text += "<meta name=\"viewport\" content=\"width=device-width, initial-scale=1\">\n<meta name=\"color-scheme\" content=\"light dark\">\n"
    text += "<title>" + HTMLEscape.text(options.title ?? "") + "</title>\n"
    if let summary = options.summary, !summary.isEmpty { writeMeta("description", summary) }
    for field in options.meta { writeMeta(field.name, field.text) }
    switch options.style {
    case .embedded: text += "<style>\n" + HTMLWriter.stylesheet + "</style>\n"
    case .linked(let address): text += "<link rel=\"stylesheet\" href=\"" + HTMLEscape.attribute(address) + "\">\n"
    }
    text += "</head>\n<body>\n<main>\n"
    writeHeader()
    write(branches)
    text += "</main>\n</body>\n</html>\n"
  }

  mutating func write(fragment branches: [BlockBranch]) {
    text = "<meta charset=\"utf-8\">\n"
    write(branches)
  }

  private mutating func writeMeta(_ name: String, _ content: String) {
    text += "<meta name=\"" + HTMLEscape.attribute(name) + "\" content=\"" + HTMLEscape.attribute(content) + "\">\n"
  }

  private mutating func writeHeader() {
    let cover = options.cover.flatMap(links.file)
    guard hasTitle || options.icon != nil || cover != nil || options.properties != nil || !(options.summary ?? "").isEmpty else { return }
    text += "<header>\n"
    if let cover { text += "<img class=\"page-cover-image\" src=\"" + HTMLEscape.attribute(cover) + "\" alt=\"\">\n" }
    if let icon = options.icon.flatMap(icon) { text += "<div class=\"page-header-icon\">" + icon + "</div>\n" }
    if hasTitle { text += "<h1 class=\"page-title\">" + HTMLEscape.text(options.title ?? "") + "</h1>\n" }
    if let summary = options.summary, !summary.isEmpty { text += "<p class=\"page-description\">" + HTMLEscape.text(summary) + "</p>\n" }
    if let properties = options.properties { write(properties: properties) }
    text += "</header>\n"
  }

  private mutating func write(properties: HTMLTable) {
    guard let row = properties.rows.first, !properties.columns.isEmpty else { return }
    text += "<table class=\"properties\">\n<tbody>\n"
    for (column, cell) in zip(properties.columns, row) {
      text += "<tr class=\"property-row" + (column.type.map { " property-row-" + $0.rawValue } ?? "") + "\"><th scope=\"row\">" + HTMLEscape.text(column.name) + "</th><td>"
      if let isChecked = cell.isChecked {
        text += Self.checkbox(isChecked, named: column.name)
      } else if cell.options.isEmpty {
        text += cell.text.isEmpty ? "" : inline(cell.text)
      } else {
        text += cell.options.map { option in
          "<span class=\"selected-value" + (option.color.map { " folio-back-" + $0.rawValue } ?? "") + "\">" + HTMLEscape.text(option.name) + "</span>"
        }.joined(separator: " ")
      }
      text += "</td></tr>\n"
    }
    text += "</tbody>\n</table>\n"
  }

  private static func checkbox(_ isChecked: Bool, named name: String? = nil) -> String {
    "<input type=\"checkbox\" disabled" + (isChecked ? " checked" : "") + (name.map { " aria-label=\"" + HTMLEscape.attribute($0) + "\"" } ?? "") + ">"
  }

  /// A picture is asked for as a file of which only the blob is known.
  private func icon(_ icon: PageIcon) -> String? {
    switch icon {
    case .emoji(let words): "<span class=\"icon\">" + HTMLEscape.text(words) + "</span>"
    // The app's symbols are no characters; the name is kept for reading the page again.
    case .symbol(let name, let color): "<span class=\"icon\" data-symbol=\"" + HTMLEscape.attribute(name + (color.map { "," + $0.rawValue } ?? "")) + "\"></span>"
    case .image(let blob):
      links.file(FileReference(blob: blob, name: "", type: "public.image", bytes: 0)).map { "<img class=\"icon\" src=\"" + HTMLEscape.attribute($0) + "\" alt=\"\">" }
    }
  }

  // Blocks.

  private mutating func write(_ branches: [BlockBranch]) {
    let outer = list
    list = nil
    for branch in branches { write(branch) }
    openList(nil)
    list = outer
  }

  private mutating func openList(_ type: BlockType?) {
    guard type != list else { return }
    if let list { text += list == .numbered ? "</ol>\n" : "</ul>\n" }
    switch type {
    case .numbered: text += "<ol>\n"
    case .todo: text += "<ul class=\"to-do-list\">\n"
    case nil: break
    default: text += "<ul>\n"
    }
    list = type
  }

  /// The attributes of a block's element: what a link points at, and its color.
  private mutating func attributes(_ block: Block, _ classes: [String] = [], isBackground: Bool = false, isHeading: Bool = false) -> String {
    var classes = classes
    var result = ""
    if !isFragment, isHeading || options.anchors.contains(block.id), anchored.insert(block.id).inserted {
      result += " id=\"" + HTMLEscape.attribute(HTMLWriter.anchor(of: block.id)) + "\""
    }
    var style = ""
    if let color = block.attributes.color {
      if isFragment {
        style = isBackground ? " style=\"background-color:\(HTMLColor.shades(of: color).mark)\"" : " style=\"color:\(HTMLColor.shades(of: color).text)\""
      } else {
        classes.append((isBackground ? "folio-back-" : "folio-text-") + color.rawValue)
      }
    }
    if !classes.isEmpty { result += " class=\"" + classes.joined(separator: " ") + "\"" }
    return result + style
  }

  private func inline(_ words: RichText) -> String { HTMLInlineWriter.text(words, links, isFragment: isFragment) }

  // What goes from a block to those in it does little else, since a build without optimization keeps room on the stack for all that a function names.

  private mutating func write(_ branch: BlockBranch) {
    switch branch.block.type.known {
    case .column, .conditional: for child in branch.children { write(child) }
    case .synced, .databaseView: expand(branch)
    case .bulleted, .numbered, .todo:
      writeItem(branch.block)
      if !branch.children.isEmpty {
        text += "\n"
        write(branch.children)
      }
      text += "</li>\n"
    case .toggle: writeToggle(branch)
    case .heading1, .heading2, .heading3:
      if branch.block.attributes.isToggleable { writeToggle(branch) } else { writeLine(branch) }
    case .paragraph, nil: writeLine(branch)
    case .quote:
      writeQuote(branch.block)
      write(branch.children)
      text += "</blockquote>\n"
    case .callout:
      writeCallout(branch.block)
      write(branch.children)
      text += "</div>\n</aside>\n"
    case .columns:
      openList(nil)
      text += "<div" + attributes(branch.block, ["columns"]) + ">\n"
      for column in branch.children { writeColumn(column) }
      text += "</div>\n"
    default:
      openList(nil)
      writeLeaf(branch)
    }
  }

  private mutating func writeItem(_ block: Block) {
    openList(block.type.known)
    text += "<li" + attributes(block) + ">"
    text += block.type == .todo ? "<label>" + Self.checkbox(block.isChecked) + " " + inline(block.text) + "</label>" : inline(block.text)
  }

  private mutating func writeLine(_ branch: BlockBranch) {
    openList(nil)
    if let words = line(branch.block) { text += words + "\n" }
    if branch.children.isEmpty { return }
    text += "<div class=\"indented\">\n"
    write(branch.children)
    text += "</div>\n"
  }

  private mutating func line(_ block: Block) -> String? {
    if block.type.known?.isHeading ?? false { return heading(block) }
    return block.type == .paragraph || !block.text.isBlank ? "<p" + attributes(block) + ">" + inline(block.text) + "</p>" : nil
  }

  private mutating func writeQuote(_ block: Block) {
    openList(nil)
    text += "<blockquote" + attributes(block) + ">\n<p>" + inline(block.text) + "</p>\n"
  }

  private mutating func writeColumn(_ column: BlockBranch) {
    let share = column.block.attributes.columnPermille.map { " style=\"width:\(Self.percent($0))\"" } ?? ""
    text += "<div class=\"column\"" + share + ">\n"
    write(column.block.type == .column ? column.children : [column])
    text += "</div>\n"
  }

  private mutating func writeLeaf(_ branch: BlockBranch) {
    let block = branch.block
    switch block.type.known {
    case .code: writeCode(block)
    case .divider: text += "<hr" + attributes(block) + ">\n"
    case .image, .file: writeFile(block)
    case .bookmark: writeBookmark(block)
    case .pageLink:
      guard let page = block.attributes.page, let link = links.page(page, nil) else { return }
      text += "<p" + attributes(block, ["page-link"]) + ">" + Self.link(link.address, HTMLEscape.text(link.words)) + "</p>\n"
    case .table: writeTable(branch)
    case .tableRow:
      let cells = block.attributes.cells
      text += "<p>" + cells.keys.sorted { ($0.count, $0) < ($1.count, $1) }.compactMap { cells[$0] }.map(inline).joined(separator: " | ") + "</p>\n"
    case .contents: writeContents(block)
    default: break
    }
  }

  /// Below a page's title every heading stands one level lower, so that the outline a screen reader tells is true. The class keeps the level it has here.
  private mutating func heading(_ block: Block) -> String {
    let level = block.type.known?.headingLevel ?? 1
    let tag = hasTitle && !isFragment ? "h\(level + 1)" : "h\(level)"
    return "<" + tag + attributes(block, hasTitle && !isFragment ? ["heading-\(level)"] : [], isHeading: true) + ">" + inline(block.text) + "</" + tag + ">"
  }

  private mutating func writeToggle(_ branch: BlockBranch) {
    writeSummary(branch.block)
    write(branch.children)
    text += "</details>\n"
  }

  private mutating func writeSummary(_ block: Block) {
    openList(nil)
    let title = block.type.known?.isHeading ?? false ? "<summary>" + heading(block) : "<summary" + attributes(block) + ">" + inline(block.text)
    text += "<details open>\n" + title + "</summary>\n"
  }

  private mutating func writeCallout(_ block: Block) {
    openList(nil)
    let mark = block.attributes.icon.flatMap(icon)
    text += "<aside" + attributes(block, mark == nil ? ["callout", "no-icon"] : ["callout"], isBackground: true) + " role=\"note\">\n" + (mark.map { $0 + "\n" } ?? "")
    text += "<div class=\"callout-text\">\n<p>" + inline(block.text) + "</p>\n"
  }

  private mutating func writeCode(_ block: Block) {
    let code = block.text.plain.withPlainBreaks
    let language = (block.attributes.language ?? "").split(whereSeparator: \.isWhitespace).joined(separator: "-")
    var element = "<pre><code" + (language.isEmpty ? "" : " class=\"language-" + HTMLEscape.attribute(language) + "\"") + ">"
    // The last line break of code is not shown, so one that counts is written twice.
    element += HTMLEscape.text(code) + (code.utf8.last == MarkupByte.newline ? "\n" : "") + "</code></pre>"
    writeFigure(block, [], element)
  }

  private mutating func writeFigure(_ block: Block, _ classes: [String], _ content: String) {
    let caption = block.attributes.caption
    if caption.isBlank, classes.isEmpty, !options.anchors.contains(block.id) {
      text += content + "\n"
      return
    }
    text += "<figure" + attributes(block, classes) + ">" + content + (caption.isBlank ? "" : "<figcaption>" + inline(caption) + "</figcaption>") + "</figure>\n"
  }

  private static func link(_ address: String?, _ content: String, _ more: String = "") -> String {
    guard let address, !address.isEmpty, MarkupAddress.isAllowed(address) else { return content }
    return "<a" + more + " href=\"" + HTMLEscape.attribute(address) + "\">" + content + "</a>"
  }

  private mutating func writeFile(_ block: Block) {
    let attributes = block.attributes
    guard let file = attributes.file else { return }
    let name = HTMLEscape.text(file.name)
    guard let address = links.file(file) else {
      writeFigure(block, [block.type.rawValue], name)
      return
    }
    guard block.type == .image else {
      writeFigure(block, ["file"], Self.link(address, name, " download"))
      return
    }
    var image = "<img src=\"" + HTMLEscape.attribute(address) + "\" alt=\"" + HTMLEscape.attribute(attributes.caption.isBlank ? file.name : attributes.caption.plain) + "\""
    if let width = file.width, let height = file.height { image += " width=\"\(width)\" height=\"\(height)\"" }
    let look = [attributes.widthPermille.map { "width:" + Self.percent($0) }, Self.placing(attributes.alignment)].compactMap(\.self).joined(separator: ";")
    if !look.isEmpty { image += " style=\"\(look)\"" }
    writeFigure(block, ["image"], Self.link(attributes.url, image + ">"))
  }

  private static func placing(_ alignment: BlockAlignment) -> String? {
    switch alignment {
    case .leading: nil
    case .center: "display:block;margin-inline:auto"
    case .trailing: "display:block;margin-inline:auto 0"
    }
  }

  private mutating func writeBookmark(_ block: Block) {
    guard let url = block.attributes.url, !url.isEmpty else { return }
    var card = ""
    if let title = block.attributes.linkTitle, !title.isEmpty { card += "<span class=\"bookmark-title\">" + HTMLEscape.text(title) + "</span>" }
    if let summary = block.attributes.linkSummary, !summary.isEmpty { card += "<span class=\"bookmark-description\">" + HTMLEscape.text(summary) + "</span>" }
    writeFigure(block, ["web-link"], Self.link(url, card + "<span class=\"bookmark-href\">" + HTMLEscape.text(url) + "</span>", " class=\"bookmark\""))
  }

  private mutating func writeTable(_ branch: BlockBranch) {
    let block = branch.block
    let columns = block.attributes.tableColumns.map(\.id)
    let rows = branch.children.filter { $0.block.type == .tableRow }.map(\.block)
    guard !columns.isEmpty, !rows.isEmpty else { return }
    text += "<div class=\"table-scroll\">\n<table" + attributes(block, ["simple-table"]) + ">\n"
    if !block.attributes.caption.isBlank { text += "<caption>" + inline(block.attributes.caption) + "</caption>\n" }
    for (index, row) in rows.enumerated() {
      let isHeader = index == 0 && block.attributes.hasHeaderRow
      if isHeader { text += "<thead>\n" } else if index == (block.attributes.hasHeaderRow ? 1 : 0) { text += "<tbody>\n" }
      text += "<tr>"
      let cells = row.attributes.cells
      for (place, column) in columns.enumerated() {
        let cell = cells[column].map(inline) ?? ""
        if isHeader {
          text += "<th scope=\"col\">" + cell + "</th>"
        } else if place == 0, block.attributes.hasHeaderColumn {
          text += "<th scope=\"row\">" + cell + "</th>"
        } else {
          text += "<td>" + cell + "</td>"
        }
      }
      text += "</tr>\n"
      if isHeader { text += "</thead>\n" }
    }
    if rows.count > (block.attributes.hasHeaderRow ? 1 : 0) { text += "</tbody>\n" }
    text += "</table>\n</div>\n"
  }

  private mutating func writeContents(_ block: Block) {
    guard !isFragment else { return }
    text += "<nav" + attributes(block, ["contents"]) + ">\n"
    if !headings.isEmpty {
      text += "<ul>\n"
      for heading in headings {
        let words = HTMLEscape.text(heading.text.plain.split(whereSeparator: \.isNewline).joined(separator: " "))
        text += "<li class=\"level-\(heading.level)\"><a href=\"#" + HTMLEscape.attribute(HTMLWriter.anchor(of: heading.id)) + "\">" + words + "</a></li>\n"
      }
      text += "</ul>\n"
    }
    text += "</nav>\n"
  }

  /// What a block shows from elsewhere stands in its place, unless it would show itself.
  private mutating func expand(_ branch: BlockBranch) {
    let block = branch.block
    if !expanding.contains(block.id), expanding.count < Self.deepestExpansion, let blocks = links.expansion(block) {
      expanding.append(block.id)
      for branch in blocks { write(branch) }
      expanding.removeLast()
    } else if !branch.children.isEmpty {
      for child in branch.children { write(child) }
    } else if block.type == .databaseView {
      var link = block
      link.type = .known(.pageLink)
      write(BlockBranch(link))
    }
  }

  private static func percent(_ permille: Int) -> String { permille % 10 == 0 ? "\(permille / 10)%" : "\(permille / 10).\(permille % 10)%" }
}
