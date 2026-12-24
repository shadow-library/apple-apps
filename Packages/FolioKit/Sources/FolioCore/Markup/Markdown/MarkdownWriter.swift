import Foundation

/// Writes blocks as Markdown that any program shows well and `MarkdownReader` turns into the same blocks. Markdown has no word for colors, for the width of a
/// picture, for a table's header column or for a picture as a callout's icon; those are left out.
public enum MarkdownWriter {
  public struct Options: Sendable {
    public var frontMatter = [MarkupField]()
    /// Written as the first heading.
    public var title: String?
    public var links = MarkupLinks()
    /// Leaves HTML comments, which other programs ignore, where Markdown cannot say what stands there: columns, blocks nested in text, web link cards, a callout's own
    /// icon, empty lines and the table of contents. Without them the content is the same and the arrangement is lost.
    public var writesMarkers = true

    public init() {}
  }

  public static func text(of branches: [BlockBranch], options: Options = Options()) -> String {
    var writer = MarkdownBlockWriter(options)
    writer.write(document: branches)
    return writer.text
  }
}

private struct MarkdownBlockWriter {
  /// The blocks of one container as far as they are written.
  private struct Level {
    var hasContent = false
    var previous: BlockType?
    /// The container's own text stands before its first block.
    var followsText = false
    /// The last item held more than a list, so that a gap after it is easier on the eye.
    var isLoose = false
    var number = 0
  }

  static let deepestExpansion = 4

  private let options: MarkdownWriter.Options
  private(set) var text = ""
  private var prefix = ""
  /// Stands before the next line in place of the prefix: a list item's mark.
  private var lead: String?
  private var level = Level()
  private var expanding = [BlockID]()

  init(_ options: MarkdownWriter.Options) {
    self.options = options
  }

  private var links: MarkupLinks { options.links }

  mutating func write(document branches: [BlockBranch]) {
    if !options.frontMatter.isEmpty {
      text += FrontMatter.text(of: options.frontMatter)
      level.hasContent = true
    }
    if let title = options.title, !title.isEmpty {
      begin(.heading1)
      line("# " + inline(RichText(title), .heading))
    }
    write(branches)
  }

  private mutating func write(_ branches: [BlockBranch]) { for branch in branches { write(branch) } }

  // Lines.

  private mutating func line(_ words: some StringProtocol) {
    let start = lead ?? prefix
    lead = nil
    text += start + words
    if words.isEmpty { while text.last == " " { text.removeLast() } }
    text += "\n"
  }

  private mutating func lines(_ words: String) { for part in words.split(separator: "\n", omittingEmptySubsequences: false) { line(part) } }

  private func inline(_ text: RichText, _ place: MarkdownInlineWriter.Place) -> String { MarkdownInlineWriter.text(text, in: place, links) }

  private static func isItem(_ type: BlockType?) -> Bool { type == .bulleted || type == .numbered || type == .todo }

  /// Starts a block, with an empty line before it except between the items of a list.
  private mutating func begin(_ type: BlockType, isEmpty: Bool = false) {
    var isTight = Self.isItem(type) && Self.isItem(level.previous) && !level.isLoose && (type == .numbered) == (level.previous == .numbered)
    // An empty item right below a line of text would underline it as a heading.
    if level.followsText, level.previous == nil, Self.isItem(type), !isEmpty { isTight = true }
    if level.hasContent, !isTight { line("") }
    level.number = type == .numbered ? level.number + 1 : 0
    level.hasContent = true
    level.previous = type
    level.isLoose = false
  }

  /// Writes the blocks of a container that puts something before each of its lines.
  private mutating func nest(_ branches: [BlockBranch], under mark: String = "", followsText: Bool, isItem: Bool = false) {
    guard !branches.isEmpty else { return }
    let saved = (level, prefix)
    level = Level(hasContent: true, followsText: followsText && isItem)
    prefix += mark
    write(branches)
    (level, prefix) = saved
  }

  // Blocks.

  private mutating func write(_ branch: BlockBranch) {
    let block = branch.block
    let attributes = block.attributes
    switch block.type.known {
    case .paragraph: paragraph(branch)
    case .heading1, .heading2, .heading3:
      if attributes.isToggleable { toggle(branch) } else { heading(branch) }
    case .bulleted: item(branch, "- ")
    case .todo: item(branch, "- ", box: block.isChecked ? "[x]" : "[ ]")
    case .numbered: item(branch, nil)
    case .toggle: toggle(branch)
    case .quote:
      begin(.quote)
      quoted(branch, nil)
    case .callout: callout(branch)
    case .code: code(branch)
    case .divider:
      let isFirst = text.isEmpty
      begin(.divider)
      // At the very top three dashes would open front matter.
      line(isFirst ? "***" : "---")
    case .image, .file, .bookmark, .pageLink: linked(block)
    case .table: table(branch)
    case .tableRow:
      begin(.paragraph)
      line(row(block, attributes.cells.keys.sorted { ($0.count, $0) < ($1.count, $1) }))
    case .columns: columns(branch)
    case .column, .conditional: write(branch.children)
    case .synced, .databaseView: expand(branch)
    case .contents:
      begin(.contents)
      line(options.writesMarkers ? MarkdownMarker(name: .contents).text : "[TOC]")
    case nil:
      if !block.text.isBlank { paragraph(BlockBranch(Block(id: block.id, .paragraph, block.text), [])) }
      write(branch.children)
    }
  }

  private mutating func paragraph(_ branch: BlockBranch) {
    let block = branch.block
    let words = inline(block.text, .paragraph(isItem: false))
    if !words.isEmpty || options.writesMarkers {
      begin(.paragraph)
      var isMentionAlone = false
      if block.text.spans.count == 1, case .page(let page) = block.text.spans[0].style.target { isMentionAlone = links.page(page, nil)?.address != nil }
      lines((words.isEmpty ? "<br>" : words) + (isMentionAlone && options.writesMarkers ? " " + MarkdownMarker(name: .text).text : ""))
    }
    writeNested(branch.children)
  }

  /// Markdown nests only in lists and quotes, so what is nested in a line of text stands between two markers.
  private mutating func writeNested(_ children: [BlockBranch]) {
    guard !children.isEmpty else { return }
    guard options.writesMarkers else { return write(children) }
    line("")
    line(MarkdownMarker(name: .nested).text)
    nest(children, followsText: false)
    line("")
    line(MarkdownMarker(name: .nested, isEnd: true).text)
  }

  private mutating func heading(_ branch: BlockBranch) {
    begin(.heading1)
    let words = inline(branch.block.text, .heading)
    line(String(repeating: "#", count: branch.block.type.known?.headingLevel ?? 1) + (words.isEmpty ? "" : " " + words))
    writeNested(branch.children)
  }

  private mutating func item(_ branch: BlockBranch, _ mark: String?, box: String? = nil) {
    let block = branch.block
    var words = inline(block.text, .paragraph(isItem: box == nil))
    begin(block.type.known ?? .bulleted, isEmpty: words.isEmpty && box == nil)
    if words.isEmpty, !branch.children.isEmpty { words = "<br>" }
    let mark = mark ?? "\(level.number). "
    let saved = prefix
    lead = (lead ?? prefix) + mark
    prefix += String(repeating: " ", count: mark.count)
    lines(box.map { words.isEmpty ? $0 : $0 + " " + words } ?? words)
    // A line that is only a tag would take the next line with it into a block of HTML.
    nest(branch.children, followsText: words != "<br>", isItem: true)
    prefix = saved
    level.isLoose = branch.children.contains { !Self.isItem($0.block.type.known) }
  }

  /// `head` stands on a line of its own before the text.
  private mutating func quoted(_ branch: BlockBranch, _ head: String?) {
    let saved = prefix
    prefix += "> "
    if let head { line(head) }
    var words = inline(branch.block.text, head == nil ? .paragraph(isItem: false) : .continuation)
    // Without words of its own the quote would take the first paragraph in it for them.
    if words.isEmpty, let first = branch.children.first?.block.type.known, !Self.isItem(first), !first.isHeading, first != .code, first != .quote { words = "<br>" }
    if !words.isEmpty || (head == nil && branch.children.isEmpty) { lines(words) }
    if words.isEmpty, head == nil {
      let outer = level
      level = Level()
      write(branch.children)
      level = outer
    } else {
      nest(branch.children, followsText: true)
    }
    prefix = saved
  }

  private mutating func callout(_ branch: BlockBranch) {
    let (kind, isExact) = MarkdownCallout.nearest(to: branch.block)
    begin(.callout)
    if !isExact, options.writesMarkers { line(MarkdownCallout.marker(for: branch.block).text) }
    quoted(branch, "[!" + kind.name + "]")
  }

  private mutating func toggle(_ branch: BlockBranch) {
    begin(.toggle)
    var title = inline(branch.block.text, .tag)
    if let level = branch.block.type.known?.headingLevel { title = "<h\(level)>" + title + "</h\(level)>" }
    line("<details>")
    line("<summary>" + title + "</summary>")
    nest(branch.children, followsText: false)
    line("")
    line("</details>")
  }

  private mutating func code(_ branch: BlockBranch) {
    let code = branch.block.text.plain.withPlainBreaks
    var longest = 0
    var run = 0
    for byte in code.utf8 {
      run = byte == MarkupByte.backtick ? run + 1 : 0
      longest = max(longest, run)
    }
    let fence = String(repeating: "`", count: max(longest + 1, 3))
    let language = (branch.block.attributes.language ?? "").replacing("`", with: "").split(whereSeparator: \.isWhitespace).joined(separator: "-")
    begin(.code)
    line(fence + language)
    if !code.isEmpty { lines(code) }
    line(fence)
    caption(branch.block)
  }

  private mutating func caption(_ block: Block) {
    let words = inline(block.attributes.caption, .paragraph(isItem: false))
    guard !words.isEmpty else { return }
    begin(.paragraph)
    lines(words)
  }

  /// A block that is one link: a picture, a file, a page or a web link card.
  private mutating func linked(_ block: Block) {
    let attributes = block.attributes
    var address: String?
    var words = attributes.caption
    var suffix = ""
    switch block.type.known {
    case .pageLink:
      guard let link = attributes.page.flatMap({ links.page($0, nil) }) else { return }
      address = link.address
      words = RichText(link.words)
    case .bookmark:
      address = attributes.url.flatMap { MarkupAddress.isAllowed($0) && !$0.isEmpty ? $0 : nil }
      words = RichText(attributes.linkTitle ?? address ?? "", InlineStyle(target: address.map { .url($0) }))
      if options.writesMarkers, address != nil { suffix = " " + MarkdownMarker(name: .bookmark).text }
    default:
      address = attributes.file.flatMap(links.file)
      if words.isBlank { words = RichText(attributes.file?.name ?? "") }
    }
    guard !words.isBlank || address != nil else { return }
    begin(.paragraph)
    if block.type == .bookmark, let address, let summary = attributes.linkSummary, !summary.isEmpty {
      line("[" + label(words) + "](" + MarkdownInlineWriter.destination(address) + " " + Self.title(summary) + ")" + suffix)
    } else if block.type == .bookmark {
      line(inline(words, .heading) + suffix)
    } else if let address {
      let link = "[" + label(words) + "](" + MarkdownInlineWriter.destination(address) + ")"
      if block.type == .image, let url = attributes.url, MarkupAddress.isAllowed(url) {
        line("[!" + link + "](" + MarkdownInlineWriter.destination(url) + ")")
      } else {
        line((block.type == .image ? "!" : "") + link)
      }
    } else {
      lines(inline(words, .paragraph(isItem: false)))
    }
    if block.type == .bookmark { caption(block) }
  }

  /// The words of a link that is written around them, which can hold no link themselves.
  private func label(_ words: RichText) -> String { inline(words.mappingTargets { _ in nil }, .label) }

  private static func title(_ text: String) -> String {
    let words = text.split(whereSeparator: \.isNewline).joined(separator: " ")
    return "\"" + words.replacingSigns { [MarkupByte.backslash, UInt8(ascii: "\""), UInt8(ascii: "&")].contains($0) ? "\\" + String(UnicodeScalar($0)) : nil } + "\""
  }

  private mutating func table(_ branch: BlockBranch) {
    let columns = branch.block.attributes.tableColumns.map(\.id)
    let rows = branch.children.filter { $0.block.type == .tableRow }.map(\.block)
    guard !columns.isEmpty else { return }
    begin(.table)
    var body = rows[...]
    if branch.block.attributes.hasHeaderRow, let first = body.popFirst() { line(row(first, columns)) } else { line("|" + String(repeating: "  |", count: columns.count)) }
    line("|" + String(repeating: " --- |", count: columns.count))
    for block in body { line(row(block, columns)) }
    caption(branch.block)
  }

  private func row(_ block: Block, _ columns: [String]) -> String {
    let cells = block.attributes.cells
    return "|" + columns.map { " " + (cells[$0].map { inline($0, .cell) } ?? "") + " |" }.joined()
  }

  private mutating func columns(_ branch: BlockBranch) {
    guard options.writesMarkers else { return write(branch.children) }
    begin(.columns)
    line(MarkdownMarker(name: .columns).text)
    for (index, column) in branch.children.enumerated() {
      if index > 0 { line("") }
      line(MarkdownMarker(name: .column, arguments: column.block.attributes.columnPermille.map { [String($0)] } ?? []).text)
      nest(column.block.type == .column ? column.children : [column], followsText: false)
    }
    line("")
    line(MarkdownMarker(name: .columns, isEnd: true).text)
  }

  /// What a block shows from elsewhere stands in its place, unless it would show itself.
  private mutating func expand(_ branch: BlockBranch) {
    let block = branch.block
    if !expanding.contains(block.id), expanding.count < Self.deepestExpansion, let blocks = links.expansion(block) {
      expanding.append(block.id)
      write(blocks)
      expanding.removeLast()
    } else if !branch.children.isEmpty {
      write(branch.children)
    } else if block.type == .databaseView, block.attributes.page != nil {
      var link = block
      link.type = .known(.pageLink)
      linked(link)
    }
  }
}
