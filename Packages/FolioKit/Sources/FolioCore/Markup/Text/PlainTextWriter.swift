/// Writes blocks as text that reads well without any markup, for a plain text file or a program that takes nothing else.
public enum PlainTextWriter {
  public struct Options: Sendable {
    public var links = MarkupLinks()
    /// Whether a link's address follows its words.
    public var showsAddresses = true

    public init() {}
  }

  public static func text(of branches: [BlockBranch], options: Options = Options()) -> String {
    var writer = PlainTextBlockWriter(options)
    writer.write(branches)
    return writer.lines.joined(separator: "\n") + (writer.lines.isEmpty ? "" : "\n")
  }

  /// The words of a text on their own, mentions with their titles of now.
  public static func text(of text: RichText, options: Options = Options()) -> String { PlainTextBlockWriter(options).words(text) }
}

private struct PlainTextBlockWriter {
  private static let deepestExpansion = 4

  private let options: PlainTextWriter.Options
  private(set) var lines = [String]()
  private var indent = ""
  private var isAfterItem = false
  private var expanding = [BlockID]()

  init(_ options: PlainTextWriter.Options) {
    self.options = options
  }

  private var links: MarkupLinks { options.links }

  func words(_ text: RichText) -> String {
    var result = ""
    for (index, span) in text.spans.enumerated() {
      var label = span.text.withPlainBreaks
      var address: String?
      switch span.style.target {
      case .url(let url):
        // One link can have several styles; its address stands after the last.
        let next = index + 1 < text.spans.count ? text.spans[index + 1].style.target : nil
        if next != span.style.target { address = url }
      case .page(let page): (label, address) = mention(links.page(page, nil), label)
      case .block(let page, let block): (label, address) = mention(links.page(page, block), label)
      case .date(let date): label = links.date(date, label)
      case nil: break
      }
      result += label
      if options.showsAddresses, let address, !address.isEmpty, !Self.names(label, address) { result += " (" + address + ")" }
    }
    return result
  }

  private func mention(_ link: MarkupLink?, _ label: String) -> (String, String?) { (link?.title.flatMap { $0.isEmpty ? nil : $0 } ?? label, link?.address) }

  private static func names(_ label: String, _ address: String) -> Bool {
    label == address || address == "mailto:" + label || address == "tel:" + label || address == "https://" + label || address == "http://" + label
      || address == "https://" + label + "/"
  }

  /// Lines of one block, with an empty line before them unless they go on with a list.
  private mutating func add(_ text: String, isItem: Bool = false) {
    if !lines.isEmpty, !(isItem && isAfterItem) { lines.append("") }
    for line in text.split(separator: "\n", omittingEmptySubsequences: false) { lines.append(line.isEmpty ? "" : indent + line) }
    isAfterItem = isItem
  }

  private mutating func nest(_ branches: [BlockBranch], _ width: Int) {
    let outer = indent
    indent += String(repeating: " ", count: width)
    write(branches)
    indent = outer
  }

  mutating func write(_ branches: [BlockBranch]) {
    var number = 0
    for branch in branches {
      number = branch.block.type == .numbered ? number + 1 : 0
      write(branch, number)
    }
  }

  private mutating func item(_ sign: String, _ branch: BlockBranch) {
    let text = words(branch.block.text)
    let breaks = "\n" + String(repeating: " ", count: sign.count)
    add(sign + text.replacing("\n", with: breaks), isItem: true)
    nest(branch.children, sign.count)
  }

  private mutating func write(_ branch: BlockBranch, _ number: Int) {
    let block = branch.block
    let attributes = block.attributes
    switch block.type.known {
    case .bulleted: item("\u{2022} ", branch)
    case .numbered: item("\(number). ", branch)
    case .todo: item(block.isChecked ? "[x] " : "[ ] ", branch)
    case .paragraph, .heading1, .heading2, .heading3, .toggle, .quote, .callout, nil:
      var text = words(block.text)
      if block.type == .callout, case .emoji(let icon) = attributes.icon { text = text.isEmpty ? icon : icon + " " + text }
      if !text.allSatisfy(\.isWhitespace) { add(text) }
      nest(branch.children, block.type.known?.isHeading ?? false || block.type == .callout || block.type == .quote ? 0 : 2)
    case .code: if !block.text.isEmpty { add(block.text.plain.withPlainBreaks) }
    case .divider: add("---")
    case .image, .file:
      guard let file = attributes.file else { return }
      add(link(attributes.caption.isBlank ? file.name : words(attributes.caption), links.file(file)))
    case .bookmark:
      guard let url = attributes.url, !url.isEmpty else { return }
      add(link(attributes.linkTitle ?? url, url))
    case .pageLink:
      guard let link = attributes.page.flatMap({ links.page($0, nil) }), !link.words.isEmpty else { return }
      add(self.link(link.words, link.address))
    case .table: table(branch)
    case .tableRow: add(row(block, attributes.cells.keys.sorted { ($0.count, $0) < ($1.count, $1) }))
    case .columns, .column, .conditional: write(branch.children)
    case .synced, .databaseView: expand(branch)
    case .contents: break
    }
  }

  private func link(_ label: String, _ address: String?) -> String {
    guard options.showsAddresses, let address, !address.isEmpty, !Self.names(label, address), MarkupAddress.relative(address)?.path != label else { return label }
    return label + " (" + address + ")"
  }

  private mutating func table(_ branch: BlockBranch) {
    let columns = branch.block.attributes.tableColumns.map(\.id)
    let rows = branch.children.filter { $0.block.type == .tableRow }
    guard !columns.isEmpty, !rows.isEmpty else { return }
    if !branch.block.attributes.caption.isBlank { add(words(branch.block.attributes.caption)) }
    add(rows.map { row($0.block, columns) }.joined(separator: "\n"))
  }

  /// Cells with a tab between, as spreadsheets take them.
  private func row(_ block: Block, _ columns: [String]) -> String {
    let cells = block.attributes.cells
    return columns.map { column in cells[column].map { words($0).replacing("\n", with: " ").replacing("\t", with: " ") } ?? "" }.joined(separator: "\t")
  }

  private mutating func expand(_ branch: BlockBranch) {
    let block = branch.block
    if !expanding.contains(block.id), expanding.count < Self.deepestExpansion, let blocks = links.expansion(block) {
      expanding.append(block.id)
      write(blocks)
      expanding.removeLast()
    } else if !branch.children.isEmpty {
      write(branch.children)
    } else if block.type == .databaseView, let link = block.attributes.page.flatMap({ links.page($0, nil) }), !link.words.isEmpty {
      add(self.link(link.words, link.address))
    }
  }
}
