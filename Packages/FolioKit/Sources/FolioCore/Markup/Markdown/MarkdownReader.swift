import Foundation
import ShadowCore

public struct MarkdownDocument: Hashable, Sendable {
  public var frontMatter: [MarkupField]
  public var title: String?
  public var branches: [BlockBranch]

  public init(frontMatter: [MarkupField] = [], title: String? = nil, branches: [BlockBranch] = []) {
    self.frontMatter = frontMatter
    self.title = title
    self.branches = branches
  }
}

/// Reads CommonMark with GitHub's additions, front matter, and what Notion and Obsidian write beside them. What is not understood stays in the text as it was written.
public enum MarkdownReader {
  public struct Options: Sendable {
    /// Takes a first heading of level 1 for the title, so that it is not in the blocks too. Text pasted into a page keeps it.
    public var takesTitle = false
    public var readsFrontMatter = true
    /// Whether a line break inside a paragraph stays one. CommonMark reads it as a space; Notion, Obsidian and chats mean a new line.
    public var keepsLineBreaks = false
    /// Whether four spaces make a code block. Without, they nest a paragraph in the one before, as a Notion export has it.
    public var readsIndentedCode = true
    public var resolver = MarkupResolver()
    public var limits = MarkupLimits()
    public var makeID: @Sendable () -> UUID = { UUID.v7() }

    public init() {}
  }

  public static func read(_ text: String, options: Options = Options()) throws(FolioError) -> MarkdownDocument {
    try options.limits.check(bytes: text.utf8.count)
    let bytes = MarkupByte.lines(of: text)
    let head = options.readsFrontMatter ? FrontMatter.read(bytes) : nil
    let blocks = try MarkdownBlocks(bytes, from: head?.end ?? 0, readsIndentedCode: options.readsIndentedCode, limits: options.limits)
    let maker = BlockMaker(resolver: options.resolver, makeID: options.makeID)
    let converter = MarkdownConverter(nodes: blocks.nodes, context: MarkdownContext(maker: maker, keepsLineBreaks: options.keepsLineBreaks, definitions: blocks.definitions))
    var document = MarkdownDocument(frontMatter: head?.fields ?? [], branches: converter.branches(in: 0))
    document.title = document.frontMatter["title"]?.text
    if options.takesTitle, let first = document.branches.first, first.block.type == .heading1, first.children.isEmpty, !first.block.text.isBlank {
      let words = first.block.text.plain
      // A heading has no spaces around it, which a title can have.
      if document.title.map({ $0.trimmingCharacters(in: .whitespaces) == words.trimmingCharacters(in: .whitespaces) }) ?? true {
        document.title = document.title ?? words
        document.branches.removeFirst()
      }
    }
    return document
  }
}

/// Makes blocks of the nodes a document was split into.
struct MarkdownConverter {
  let nodes: [MarkdownBlocks.Node]
  let context: MarkdownContext

  private var maker: BlockMaker { context.maker }

  func branches(in parent: Int) -> [BlockBranch] { branches(from: nodes[parent].children[...]) }

  private func branches(from children: ArraySlice<Int>) -> [BlockBranch] {
    var result = [BlockBranch]()
    var callout: MarkdownMarker?
    for index in children {
      let node = nodes[index]
      switch node.kind {
      case .nested, .indented: result.nest(branches(in: index))
      case .marker(let marker):
        if marker.name == .callout { callout = marker }
        if marker.name == .contents { result.append(BlockBranch(maker.block(.contents))) }
        continue
      default:
        var made = branches(of: index, node)
        if let callout, made.first?.block.type.known == .callout { MarkdownCallout.restore(callout, on: &made[0].block) }
        result += made
      }
      callout = nil
    }
    return result
  }

  private func branches(of index: Int, _ node: MarkdownBlocks.Node) -> [BlockBranch] {
    switch node.kind {
    case .document, .column, .nested, .indented, .marker: return branches(in: index)
    case .paragraph: return paragraph(node.text)
    case .heading(let level): return line(level == 1 ? .heading1 : level == 2 ? .heading2 : .heading3, node.text)
    case .rule: return [BlockBranch(maker.block(.divider))]
    case .code(let language): return [code(node.text, language)]
    case .math: return [code(node.text, "latex")]
    case .html: return html(node.text)
    case .table: return table(node)
    case .quote: return [quote(index)]
    case .item(let isOrdered, _): return [item(index, isOrdered: isOrdered)]
    case .details: return [toggle(index, node)]
    case .aside:
      var callout = holder(.callout, of: node.children, from: nil)
      MarkdownCallout.takeIcon(of: &callout)
      return [callout]
    case .columns: return columns(node)
    }
  }

  private func code(_ text: [UInt8], _ language: String) -> BlockBranch {
    BlockBranch(maker.block(.code, RichText(String(decoding: text, as: UTF8.self))) { $0.attributes.language = language.isEmpty ? nil : language })
  }

  /// One line of a type, and after it the pictures and files that stood in it.
  private func line(_ type: BlockType, _ text: [UInt8]) -> [BlockBranch] {
    let (words, blocks) = context.content(of: text).split()
    return [BlockBranch(maker.block(type, words))] + blocks.map { BlockBranch($0) }
  }

  private func paragraph(_ text: [UInt8]) -> [BlockBranch] {
    var text = text
    while let last = text.last, MarkupByte.isWhitespace(last) { text.removeLast() }
    let marker = MarkdownMarker.cutSuffix(of: &text)
    guard !text.isEmpty else { return [] }
    let parts = context.content(of: text).parts
    if parts.count == 1, case .text(let words) = parts[0], let span = words.spans.first, words.spans.count == 1 {
      switch span.style.target {
      case .page(let page) where marker?.name != .text: return [BlockBranch(maker.block(.pageLink) { $0.attributes.page = page })]
      case .url(let url) where marker?.name == .bookmark: return [BlockBranch(bookmark(text, url, span.text))]
      default: break
      }
    }
    if marker == nil, ["[TOC]", "[[TOC]]", "[[_TOC_]]"].contains(where: { $0.utf8.elementsEqual(text.map { MarkupByte.isLetter($0) ? $0 & 0xDF : $0 }) }) {
      return [BlockBranch(maker.block(.contents))]
    }
    return parts.map { part in
      switch part {
      case .text(let words): BlockBranch(maker.block(.paragraph, words))
      case .block(let block): BlockBranch(block)
      }
    }
  }

  private func bookmark(_ text: [UInt8], _ url: String, _ words: String) -> Block {
    var scanner = MarkdownScanner(text, (text.lastIndex(of: UInt8(ascii: "]")) ?? text.count - 1) + 1)
    let hasAddress = scanner.take(UInt8(ascii: "(")) && scanner.address() != nil && scanner.skipWhitespace()
    let summary = hasAddress ? scanner.title() : nil
    return maker.block(.bookmark) { block in
      block.attributes.url = url
      block.attributes.linkTitle = words == url ? nil : words
      block.attributes.linkSummary = summary
    }
  }

  /// A block that takes its first paragraph for its own text and nests the rest.
  private func holder(_ type: BlockType, of children: [Int], from text: [UInt8]?) -> BlockBranch {
    var rest = children[...]
    var words = text
    if words == nil, let first = rest.first, nodes[first].kind == .paragraph {
      words = nodes[first].text
      rest.removeFirst()
    }
    let (own, blocks) = words.map { context.content(of: trimmed($0)).split() } ?? (.empty, [])
    return BlockBranch(maker.block(type, own), blocks.map { BlockBranch($0) } + branches(from: rest))
  }

  private func trimmed(_ text: [UInt8]) -> [UInt8] { Array(MarkupByte.trimmed(text[...])) }

  private func item(_ index: Int, isOrdered: Bool) -> BlockBranch {
    let children = nodes[index].children
    var type: BlockType = isOrdered ? .numbered : .bulleted
    var isChecked = false
    var text: [UInt8]?
    if let first = children.first, nodes[first].kind == .paragraph {
      let line = nodes[first].text
      if line.count >= 3, line[0] == UInt8(ascii: "["), line[2] == UInt8(ascii: "]"), line.count == 3 || MarkupByte.isWhitespace(line[3]),
        line[1] == MarkupByte.space || line[1] | 0x20 == UInt8(ascii: "x")
      {
        type = .todo
        isChecked = line[1] != MarkupByte.space
        text = Array(line.dropFirst(3))
      }
    }
    var branch = holder(type, of: text == nil ? children : Array(children.dropFirst()), from: text)
    branch.block.isChecked = isChecked
    return branch
  }

  private func quote(_ index: Int) -> BlockBranch {
    let children = nodes[index].children
    guard let first = children.first, nodes[first].kind == .paragraph, let head = MarkdownCallout.Head(nodes[first].text) else { return holder(.quote, of: children, from: nil) }
    var branch: BlockBranch
    if head.title.isEmpty {
      let isAlone = MarkupByte.isBlank(head.rest[...])
      branch = holder(.callout, of: Array(children.dropFirst()), from: isAlone ? nil : head.rest)
    } else {
      branch = holder(.callout, of: Array(children.dropFirst()), from: head.title)
      if !MarkupByte.isBlank(head.rest[...]) { branch.children.insert(contentsOf: paragraph(head.rest), at: 0) }
    }
    head.kind.apply(to: &branch.block)
    return branch
  }

  private func toggle(_ index: Int, _ node: MarkdownBlocks.Node) -> BlockBranch {
    var title = trimmed(node.text)
    var type = BlockType.toggle
    if let tag = HTMLTokens.strictTag(at: 0, in: title), let level = tag.tag.headingLevel, !tag.isEnd, title.suffix(5).elementsEqual("</\(tag.name)>".utf8) {
      type = level == 1 ? .heading1 : level == 2 ? .heading2 : .heading3
      title = trimmed(Array(title[tag.end...].dropLast(5)))
    }
    let (words, blocks) = context.content(of: title).split()
    let block = maker.block(type, words) { if type != .toggle { $0.attributes.isToggleable = true } }
    return BlockBranch(block, blocks.map { BlockBranch($0) } + branches(in: index))
  }

  /// A table, and after it the pictures and files that stood in its cells, which hold only words.
  private func table(_ node: MarkdownBlocks.Node) -> [BlockBranch] {
    var rows = [[RichText]]()
    var files = [Block]()
    for (index, start) in node.lineStarts.enumerated() {
      let end = index + 1 < node.lineStarts.count ? node.lineStarts[index + 1] - 1 : node.text.count
      rows.append(
        MarkdownTable.cells(of: node.text[start..<end]).map { cell in
          let (words, blocks) = context.content(of: cell).split()
          files += blocks
          return words
        })
    }
    // GitHub's tables cannot be without a header, so one without words in it says that there is none.
    let hasHeader = rows.first?.contains { !$0.isEmpty } ?? false
    if !hasHeader, rows.count > 1 {
      let width = rows[0].count
      rows.removeFirst()
      if rows[0].count < width { rows[0] += [RichText](repeating: .empty, count: width - rows[0].count) }
    }
    return [maker.table(rows, hasHeaderRow: hasHeader)] + files.map { BlockBranch($0) }
  }

  private func columns(_ node: MarkdownBlocks.Node) -> [BlockBranch] {
    var result = [BlockBranch]()
    var columns = [BlockBranch]()
    for child in node.children {
      guard case .column(let share) = nodes[child].kind else {
        result += branches(of: child, nodes[child])
        continue
      }
      columns.append(BlockBranch(maker.block(.column) { $0.attributes.columnPermille = share }, branches(in: child)))
    }
    return result + maker.columns(columns)
  }

  /// HTML that is made only of elements this reader knows becomes what it means; any other stays as it was written, to be seen and never run.
  private func html(_ text: [UInt8]) -> [BlockBranch] {
    if HTMLReader.understands(text) { return HTMLReader.fragment(text, maker) }
    return [BlockBranch(maker.block(.paragraph, RichText(String(decoding: MarkupByte.trimmed(text[...]), as: UTF8.self))))]
  }
}

extension BlockMaker {
  /// A row of columns; what would be a single one needs no row.
  func columns(_ columns: [BlockBranch]) -> [BlockBranch] { columns.count > 1 ? [BlockBranch(block(.columns), columns)] : columns.flatMap(\.children) }
}

extension [BlockBranch] {
  /// Puts branches inside the last one, or after it when nothing can be nested in it.
  mutating func nest(_ inner: [BlockBranch]) {
    guard let last = indices.last, self[last].block.type.known?.acceptsChildren ?? false else {
      self += inner
      return
    }
    self[last].children += inner
  }
}
