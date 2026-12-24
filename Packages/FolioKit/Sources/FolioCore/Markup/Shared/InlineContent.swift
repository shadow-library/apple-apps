import Foundation

/// A run of text as a reader collects it: words with styles, line breaks, and the pictures and files met among them, which only blocks can hold.
struct InlineContent {
  private enum Entry {
    case span(InlineSpan)
    case lineBreak(InlineSpan)
    /// `words` stand in the text for a file that is named within a sentence.
    case block(Block, words: RichText)
  }

  enum Part {
    case text(RichText)
    case block(Block)
  }

  private var entries = [Entry]()
  private var hasBlocks = false
  /// Words from here on are not joined to those before.
  private var mark = 0

  var isEmpty: Bool { entries.isEmpty }

  mutating func append(_ text: String, _ style: InlineStyle = .plain) {
    guard !text.isEmpty else { return }
    if entries.count > mark, case .span(var last)? = entries.last, last.style == style, !style.isMention {
      entries.removeLast()
      last.text += text
      entries.append(.span(last))
    } else {
      entries.append(.span(InlineSpan(text, style)))
    }
  }

  /// A break of the source's lines, which is a space or a new line in the text.
  mutating func appendBreak(_ text: String, _ style: InlineStyle = .plain) { entries.append(.lineBreak(InlineSpan(text, style))) }

  mutating func append(_ block: Block, words: RichText = .empty) {
    hasBlocks = true
    entries.append(.block(block, words: words))
  }

  mutating func append(_ other: InlineContent) {
    hasBlocks = hasBlocks || other.hasBlocks
    entries += other.entries
  }

  var count: Int { entries.count }

  /// The place where a link or a date begins, for `cut`.
  mutating func begin() -> Int {
    mark = entries.count
    return mark
  }

  /// Takes out what was added from a place on.
  mutating func cut(from start: Int) -> InlineContent {
    var inner = InlineContent()
    guard start < entries.count else { return inner }
    inner.entries = Array(entries[start...])
    inner.hasBlocks = hasBlocks
    entries.removeSubrange(start...)
    return inner
  }

  /// A last line break, which a browser does not show; one that is all there is stands for an empty line and stays.
  mutating func dropTrailingBreak() {
    guard case .lineBreak? = entries.last, entries.contains(where: { if case .lineBreak = $0 { false } else { true } }) else { return }
    entries.removeLast()
  }

  mutating func changeLastBlock(_ change: (inout Block) -> Void) {
    guard case .block(var block, let words)? = entries.last else { return }
    change(&block)
    entries[entries.count - 1] = .block(block, words: words)
  }

  /// All words as one text, and the blocks that stood among them.
  func split() -> (text: RichText, blocks: [Block]) {
    guard hasBlocks else { return (Self.text(of: entries[...]).withoutLoneBreak, []) }
    var texts = [InlineSpan]()
    var blocks = [Block]()
    for part in parts {
      switch part {
      case .text(let words): texts += texts.isEmpty ? words.spans : [InlineSpan("\n")] + words.spans
      case .block(let block): blocks.append(block)
      }
    }
    return (RichText(texts), blocks)
  }

  /// Words and blocks in reading order. A block alone on its line stands between the lines around it; one within a line comes after the words, so that no sentence is
  /// torn apart, unless the text begins with it.
  var parts: [Part] {
    guard hasBlocks else { return [.text(Self.text(of: entries[...]).withoutLoneBreak)] }
    var parts = [Part]()
    var text = [Entry]()
    var waiting = [Block]()
    func closeText() {
      let words = Self.text(of: text[...]).trimmed
      if !words.isEmpty { parts.append(.text(words)) }
      parts += waiting.map { .block($0) }
      text = []
      waiting = []
    }
    for line in entries.split(omittingEmptySubsequences: true, whereSeparator: { if case .lineBreak = $0 { true } else { false } }) {
      var blocks = line.compactMap { if case .block(let block, _) = $0 { block } else { nil } }
      let hasWords = line.contains { if case .span(let span) = $0 { span.style.isMention || !span.text.allSatisfy(\.isWhitespace) } else { false } }
      if hasWords || blocks.isEmpty {
        if text.isEmpty {
          let leading = line.prefix { if case .block(_, let words) = $0 { words.isEmpty } else { false } }
          parts += blocks.prefix(leading.count).map { .block($0) }
          blocks.removeFirst(leading.count)
        } else {
          text.append(entries[line.startIndex - 1])
        }
        text += line
        waiting += blocks.map { block in
          var block = block
          if block.type == .file { block.attributes.caption = .empty }
          return block
        }
      } else {
        closeText()
        parts += blocks.map { .block($0) }
      }
    }
    closeText()
    return parts
  }

  private static func text(of entries: ArraySlice<Entry>) -> RichText {
    var spans = [InlineSpan]()
    var isAfterGap = false
    func add(_ span: InlineSpan) {
      if spans.last?.style == span.style, !span.style.isMention {
        spans[spans.count - 1].text += span.text
      } else {
        spans.append(span)
      }
    }
    for entry in entries {
      switch entry {
      case .span(var span), .lineBreak(var span):
        // The spaces on both sides of a picture that was taken out are one.
        if isAfterGap, !span.style.isMention, span.text.utf8.first == MarkupByte.space, spans.last?.text.utf8.last == MarkupByte.space {
          span.text = String(decoding: span.text.utf8.dropFirst(), as: UTF8.self)
        }
        add(span)
        isAfterGap = false
      case .block(_, let words):
        for span in words.spans { add(span) }
        isAfterGap = words.isEmpty
      }
    }
    return RichText(spans)
  }
}

extension RichText {
  /// A line break with nothing beside it stands for an empty line, so that a block without words can be written at all.
  var withoutLoneBreak: RichText {
    guard let last = spans.last, spans.allSatisfy({ $0.text.allSatisfy { $0 == "\n" } }) else { return self }
    return RichText(spans.dropLast() + [InlineSpan(String(last.text.dropLast()), last.style)])
  }

  /// Without white space at either end. A mention is no white space, whatever its label.
  var trimmed: RichText { trimmed { $0.isWhitespace } }

  func trimmed(_ isTrimmed: (Character) -> Bool) -> RichText {
    var spans = spans
    while let first = spans.first, !first.style.isMention {
      let rest = first.text.drop(while: isTrimmed)
      spans[0].text = String(rest)
      if !rest.isEmpty { break }
      spans.removeFirst()
    }
    while let last = spans.last, !last.style.isMention {
      guard let end = last.text.lastIndex(where: { !isTrimmed($0) }) else {
        spans.removeLast()
        continue
      }
      spans[spans.count - 1].text = String(last.text[...end])
      break
    }
    return RichText(spans)
  }
}

/// Makes the blocks of one reading, each with an id from the caller.
struct BlockMaker {
  let resolver: MarkupResolver
  let makeID: @Sendable () -> UUID

  func block(_ type: BlockType, _ text: RichText = .empty, _ change: (inout Block) -> Void = { _ in }) -> Block {
    var block = Block(id: BlockID(makeID()), type, text)
    change(&block)
    return block
  }

  /// The file an address means. A picture within the text itself is offered while it is small, and no other data is.
  func file(at address: String) -> FileReference? {
    if MarkupAddress.scheme(of: address) == "data" {
      guard address.utf8.count <= MarkupLimits.embeddedPicture, address.utf8.prefix(11).elementsEqual("data:image/".utf8) else { return nil }
    }
    return resolver.file(address)
  }

  func image(_ file: FileReference, _ address: String, caption: RichText, link: String? = nil) -> Block {
    block(.image) { image in
      image.attributes.file = file
      if !Self.names(caption, file, address) { image.attributes.caption = caption }
      if let link, link != address { image.attributes.url = link }
    }
  }

  func file(_ file: FileReference, _ address: String, label: RichText) -> Block {
    block(.file) { block in
      block.attributes.file = file
      if !Self.names(label, file, address) { block.attributes.caption = label }
    }
  }

  /// What a link means: a place in the workspace, a file, or an address. Nil when the address is none that may be kept.
  func meaning(of address: String) -> LinkMeaning? {
    if let target = resolver.target(address) { return .target(target) }
    // A place in the text itself has no address once the text is blocks.
    if address.utf8.first == UInt8(ascii: "#") { return nil }
    if let file = file(at: address) { return .file(file) }
    return MarkupAddress.isAllowed(address) && !address.isEmpty ? .target(.url(address)) : nil
  }

  /// A table block of rows of cells, as wide as its widest row.
  func table(_ rows: [[RichText]], hasHeaderRow: Bool) -> BlockBranch {
    table(
      rows.map { row in row.enumerated().map { (column: $0.offset, text: $0.element) } }, width: rows.map(\.count).max() ?? 0, hasHeaderRow: hasHeaderRow, hasHeaderColumn: false)
  }

  /// The same from only the cells that are filled.
  func table(_ rows: [[(column: Int, text: RichText)]], width: Int, hasHeaderRow: Bool, hasHeaderColumn: Bool) -> BlockBranch {
    let columns = (0..<max(width, 1)).map { TableColumn(id: "c\($0 + 1)") }
    let table = block(.table) { table in
      table.attributes.tableColumns = columns
      table.attributes.hasHeaderRow = hasHeaderRow
      table.attributes.hasHeaderColumn = hasHeaderColumn
    }
    return BlockBranch(
      table,
      rows.map { cells in
        BlockBranch(block(.tableRow) { row in row.attributes.cells = Dictionary(cells.map { (columns[$0.column].id, $0.text) }, uniquingKeysWith: { $1 }) })
      })
  }

  /// Whether the words beside a file only repeat its name, as many exporters write them.
  private static func names(_ words: RichText, _ file: FileReference, _ address: String) -> Bool {
    let text = words.plain
    guard !text.isEmpty, text != file.name, text != address else { return true }
    let path = MarkupAddress.relative(address)?.path
    let name = path?.split(separator: "/").last.map(String.init)
    return text == path || text == name || text == name?.split(separator: ".").dropLast().joined(separator: ".")
  }
}

enum LinkMeaning {
  case target(InlineTarget)
  case file(FileReference)
}

extension InlineContent {
  /// Adds a picture, or its words as a link when the picture's file is not there. Nothing is ever fetched.
  mutating func append(image address: String, file: FileReference?, caption: RichText, _ maker: BlockMaker, _ style: InlineStyle) {
    let link: String? = if case .url(let url) = style.target { url } else { nil }
    // What stands around the picture says nothing about its words.
    let own = caption.spans.map { span in
      var span = span
      span.style.marks.subtract(style.marks)
      if span.style.target == style.target { span.style.target = nil }
      return span
    }
    if let file {
      append(maker.image(file, address, caption: RichText(own), link: link))
      return
    }
    let isAddress = MarkupAddress.isAllowed(address) && !address.isEmpty
    var style = style
    if style.target == nil, isAddress { style.target = .url(address) }
    if caption.isEmpty {
      if isAddress { append(address, style) }
      return
    }
    for span in caption.spans {
      append(span.text, InlineStyle(marks: span.style.marks.union(style.marks), color: span.style.color, highlight: span.style.highlight, target: style.target))
    }
  }

  /// Adds a mention, in the style all its words share.
  mutating func appendMention(_ label: String, of target: InlineTarget, _ words: RichText, _ style: InlineStyle) {
    var common = words.spans.first?.style ?? style
    for span in words.spans {
      common.marks.formIntersection(span.style.marks)
      if common.color != span.style.color { common.color = nil }
      if common.highlight != span.style.highlight { common.highlight = nil }
    }
    common.target = target
    append(label, common)
  }

  /// Adds what a link holds. A mention is one span, whatever styles were inside it, and a link without words shows its address.
  mutating func append(_ inner: InlineContent, linkedTo address: String, _ maker: BlockMaker, _ style: InlineStyle) {
    let (words, blocks) = inner.split()
    switch maker.meaning(of: address) {
    case _ where words.isEmpty && !blocks.isEmpty: for block in blocks { append(block) }
    case .file(let file):
      append(maker.file(file, address, label: words.mappingTargets { _ in nil }), words: words.isEmpty ? RichText(file.name, style) : words)
      for block in blocks { append(block) }
    case .target(let target) where InlineStyle(target: target).isMention:
      appendMention(words.isEmpty ? MarkupAddress.relative(address)?.path ?? address : words.plain, of: target, words, style)
      for block in blocks { append(block) }
    case .target(let target):
      if inner.isEmpty { append(address, InlineStyle(marks: style.marks, color: style.color, highlight: style.highlight, target: target)) } else { append(inner) }
    case nil: append(inner)
    }
  }
}
