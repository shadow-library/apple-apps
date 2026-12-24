import Foundation

/// Finds the blocks of a Markdown document line by line, as the CommonMark reference does: each line first continues the containers it can, then may start new
/// blocks, and the rest is text. Every line is looked at once, whatever came before it.
struct MarkdownBlocks {
  enum Kind: Equatable {
    case document
    case quote
    /// `width` is how far a line must be indented to belong to the item.
    case item(isOrdered: Bool, width: Int)
    case details
    case aside
    case columns
    case column(share: Int?)
    case nested
    /// Lines four spaces in, where those are no code.
    case indented
    case paragraph
    case heading(Int)
    case code(language: String)
    case math
    case html
    case rule
    case table
    case marker(MarkdownMarker)

    var isContainer: Bool {
      switch self {
      case .document, .quote, .item, .details, .aside, .columns, .column, .nested, .indented: true
      default: false
      }
    }
  }

  /// How far a toggle's title has been read. Its words are the node's text.
  enum Summary {
    case expected
    case open
    case done
  }

  enum End {
    case fence(byte: UInt8, length: Int, indent: Int)
    case indent
    case blankLine
    case word(StaticString)
  }

  struct Node {
    var kind: Kind
    let parent: Int
    let depth: Int
    var children = [Int]()
    var isOpen = true
    /// The text of a leaf, without the marks of the containers around it, or a toggle's title.
    var text = [UInt8]()
    /// The lines of a code block or a table.
    var lineStarts = [Int]()
    var summary = Summary.expected
    var end: End?
  }

  let bytes: [UInt8]
  private let readsIndentedCode: Bool
  private(set) var nodes = [Node(kind: .document, parent: -1, depth: 0)]
  private(set) var definitions = [String: MarkdownDefinition]()
  private var tip = 0

  // The current line.
  private var offset = 0
  private var column = 0
  private var lineEnd = 0
  private var nextStart = 0
  private var nextColumn = 0
  private var indent = 0
  private var isBlank = false
  private var isInsideTab = false
  /// Where the last `</table>` and the last `$$` are, so that one without an end takes no more than its own paragraph.
  private let lastTableEnd: Int
  private let lastMathEnd: Int
  private var rowCount = 0

  init(_ bytes: [UInt8], from start: Int, readsIndentedCode: Bool, limits: MarkupLimits) throws(FolioError) {
    self.bytes = bytes
    self.readsIndentedCode = readsIndentedCode
    lastTableEnd = Self.last("</table>", in: bytes)
    lastMathEnd = Self.last("$$", in: bytes)
    var index = start
    let count = bytes.count
    while index < count {
      var end = index
      while end < count, bytes[end] != MarkupByte.newline { end += 1 }
      read(index..<end)
      index = end + 1
      try limits.check(blocks: nodes.count + rowCount)
    }
    while tip != 0 { close(tip) }
  }

  // The position in a line, where a tab reaches to the next multiple of four.

  private mutating func findText() {
    let bytes = bytes
    let end = lineEnd
    var index = offset
    var column = column
    while index < end {
      if bytes[index] == MarkupByte.space {
        column += 1
      } else if bytes[index] == MarkupByte.tab {
        column += 4 - column % 4
      } else {
        break
      }
      index += 1
    }
    isBlank = index == end
    nextStart = index
    nextColumn = column
    indent = column - self.column
  }

  private mutating func advance(columns count: Int) {
    var left = count
    while left > 0, offset < lineEnd {
      guard bytes[offset] == MarkupByte.tab else {
        isInsideTab = false
        offset += 1
        column += 1
        left -= 1
        continue
      }
      let width = 4 - column % 4
      isInsideTab = width > left
      column += min(width, left)
      if width <= left { offset += 1 }
      left -= min(width, left)
    }
  }

  private mutating func advanceToText() {
    offset = nextStart
    column = nextColumn
    isInsideTab = false
  }

  private func byte(at index: Int) -> UInt8? { index < lineEnd ? bytes[index] : nil }

  // One line.

  private mutating func read(_ line: Range<Int>) {
    (offset, column, lineEnd, isInsideTab) = (line.lowerBound, 0, line.upperBound, false)
    var container = 0
    while let last = nodes[container].children.last, nodes[last].isOpen {
      findText()
      switch continuing(last) {
      case .yes: container = last
      case .finished: return
      case .no:
        start(in: container, wholeMatch: false)
        return
      }
    }
    start(in: container, wholeMatch: true)
  }

  private enum Continuation {
    case yes
    case no
    case finished
  }

  private mutating func continuing(_ index: Int) -> Continuation {
    switch nodes[index].kind {
    case .document, .details, .aside, .columns, .column, .nested: return .yes
    case .quote:
      guard !isIndented, !isBlank, bytes[nextStart] == UInt8(ascii: ">") else { return .no }
      advanceToText()
      advance(columns: 1)
      if let next = byte(at: offset), MarkupByte.isBlank(next) { advance(columns: 1) }
      return .yes
    case .item(_, let width):
      if isBlank {
        guard !nodes[index].children.isEmpty else { return .no }
        // Spaces beyond the item's own belong to the code that may be open in it.
        advance(columns: min(indent, width))
        return .yes
      }
      guard indent >= width else { return .no }
      advance(columns: width)
      return .yes
    case .indented:
      guard isBlank || indent >= 4 else { return .no }
      advance(columns: min(indent, 4))
      return .yes
    case .paragraph, .table: return isBlank ? .no : .yes
    case .heading, .rule, .marker: return .no
    case .code:
      guard case .fence(let mark, let length, let fenceIndent) = nodes[index].end else {
        if indent >= 4 { advance(columns: 4) } else if isBlank { advanceToText() } else { return .no }
        return .yes
      }
      if indent < 4, !isBlank, bytes[nextStart] == mark {
        var end = nextStart
        while byte(at: end) == mark { end += 1 }
        if end - nextStart >= length, bytes[end..<lineEnd].allSatisfy(MarkupByte.isBlank) {
          close(index)
          return .finished
        }
      }
      advance(columns: min(indent, fenceIndent))
      return .yes
    case .math:
      let line = MarkupByte.trimmed(bytes[offset..<lineEnd])
      guard line.reversed().starts(with: "$$".utf8) else { return .yes }
      addLine(line.dropLast(2), to: index, skipsBlank: true)
      close(index)
      return .finished
    case .html:
      if case .blankLine = nodes[index].end, isBlank { return .no }
      return .yes
    }
  }

  private var isIndented: Bool { indent >= 4 && readsIndentedCode }

  private mutating func start(in matched: Int, wholeMatch: Bool) {
    var container = matched
    // A paragraph goes on without the marks of its containers, as long as nothing else starts.
    var isLazy = !wholeMatch && nodes[tip].kind == .paragraph
    search: while nodes[container].kind.isContainer || nodes[container].kind == .paragraph || nodes[container].kind == .table {
      findText()
      if nodes[container].kind == .details, readSummary(of: container) { return }
      guard !isBlank else { break }
      switch startBlock(in: container, isLazy: isLazy) {
      case .none: break search
      case .container:
        container = tip
        isLazy = false
      case .finished: return
      }
    }
    if isLazy, !isBlank { container = tip } else { closeAll(below: container) }
    addText(to: container)
  }

  /// Closes everything open inside a container.
  private mutating func closeAll(below container: Int) { while tip != container, tip != 0 { close(tip) } }

  private mutating func addText(to container: Int) {
    switch nodes[container].kind {
    case .code: addCodeLine(to: container)
    case .math: addLine(bytes[offset..<lineEnd], to: container)
    case .html:
      let lineStart = nodes[container].text.count
      addLine(bytes[offset..<lineEnd], to: container)
      if case .word(let word) = nodes[container].end, MarkdownScanner.find(word, in: nodes[container].text, from: lineStart) != nil { close(container) }
    case .paragraph, .table:
      if nodes[container].kind == .table { rowCount += 1 }
      addLine(bytes[nextStart..<lineEnd], to: container)
    default:
      guard !isBlank else { return }
      addLine(bytes[nextStart..<lineEnd], to: open(.paragraph, in: container))
    }
  }

  private mutating func addLine(_ line: ArraySlice<UInt8>, to index: Int, skipsBlank: Bool = false) {
    if skipsBlank, MarkupByte.isBlank(line) { return }
    if !nodes[index].lineStarts.isEmpty { nodes[index].text.append(MarkupByte.newline) }
    nodes[index].lineStarts.append(nodes[index].text.count)
    nodes[index].text.append(contentsOf: line)
  }

  private mutating func addCodeLine(to index: Int) {
    var line = bytes[min(offset, lineEnd)..<lineEnd]
    if isInsideTab { line = [UInt8](repeating: MarkupByte.space, count: 4 - column % 4) + line.dropFirst() }
    addLine(line, to: index)
  }

  @discardableResult
  private mutating func open(_ kind: Kind, in container: Int) -> Int {
    closeAll(below: container)
    var parent = container
    while !nodes[parent].kind.isContainer {
      close(parent)
      parent = nodes[parent].parent
    }
    nodes.append(Node(kind: kind, parent: parent, depth: nodes[parent].depth + (kind.isContainer ? 1 : 0)))
    nodes[parent].children.append(nodes.count - 1)
    tip = nodes.count - 1
    return tip
  }

  private mutating func close(_ index: Int) {
    nodes[index].isOpen = false
    tip = nodes[index].parent
    switch nodes[index].kind {
    case .paragraph: takeDefinitions(from: index)
    case .code:
      if case .indent = nodes[index].end {
        while nodes[index].text.last.map({ MarkupByte.isWhitespace($0) }) ?? false {
          guard let lineStart = nodes[index].lineStarts.last, MarkupByte.isBlank(nodes[index].text[lineStart...]) else { break }
          nodes[index].lineStarts.removeLast()
          nodes[index].text.removeSubrange(max(lineStart - 1, 0)...)
        }
      }
    default: break
    }
  }

  private mutating func takeDefinitions(from index: Int) {
    guard nodes[index].text.first == UInt8(ascii: "[") else { return }
    var scanner = MarkdownScanner(nodes[index].text, 0)
    while let (label, definition) = scanner.definition() { if definitions[label] == nil { definitions[label] = definition } }
    guard scanner.position > 0 else { return }
    nodes[index].text.removeFirst(scanner.position)
    nodes[index].lineStarts = nodes[index].text.isEmpty ? [] : [0]
  }

  // Block starts.

  private enum Start {
    case none
    case container
    case finished
  }

  private mutating func startBlock(in container: Int, isLazy: Bool) -> Start {
    let first = bytes[nextStart]
    let interruptsParagraph = nodes[container].kind == .paragraph || isLazy
    if isIndented {
      guard !interruptsParagraph, nodes[container].kind != .table else { return .none }
      advance(columns: 4)
      let code = open(.code(language: ""), in: container)
      nodes[code].end = .indent
      addCodeLine(to: code)
      return .finished
    }
    if indent >= 4, !interruptsParagraph, let last = nodes[container].children.last, canNest(in: container) {
      switch nodes[last].kind {
      case .paragraph, .heading:
        advance(columns: 4)
        open(.indented, in: container)
        return .container
      default: break
      }
    }
    switch first {
    case UInt8(ascii: ">"): return startQuote(in: container)
    case UInt8(ascii: "#"): return startHeading(in: container)
    case MarkupByte.backtick, UInt8(ascii: "~"): return startFence(first, in: container)
    case UInt8(ascii: "$"): return startMath(in: container)
    case UInt8(ascii: "<"): return startHTML(in: container, interruptsParagraph: interruptsParagraph)
    default: break
    }
    if nodes[container].kind == .paragraph, let start = startUnderlined(container, first) { return start }
    if isRule(first) {
      open(.rule, in: container)
      return .finished
    }
    return startItem(in: container, interruptsParagraph: nodes[container].kind == .paragraph)
  }

  private func canNest(in container: Int) -> Bool { nodes[container].depth < MarkupLimits.depth }

  private mutating func startQuote(in container: Int) -> Start {
    guard canNest(in: container) else { return .none }
    advanceToText()
    advance(columns: 1)
    if let next = byte(at: offset), MarkupByte.isBlank(next) { advance(columns: 1) }
    open(.quote, in: container)
    return .container
  }

  private mutating func startHeading(in container: Int) -> Start {
    var end = nextStart
    while byte(at: end) == UInt8(ascii: "#") { end += 1 }
    let level = end - nextStart
    guard level <= 6, byte(at: end).map(MarkupByte.isBlank) ?? true else { return .none }
    var text = MarkupByte.trimmed(bytes[end..<lineEnd])
    let marks = text.reversed().prefix { $0 == UInt8(ascii: "#") }.count
    if marks == text.count {
      text = []
    } else if marks > 0, MarkupByte.isBlank(text[text.endIndex - marks - 1]) {
      text = MarkupByte.trimmed(text.dropLast(marks))
    }
    let heading = open(.heading(level), in: container)
    nodes[heading].text = Array(text)
    return .finished
  }

  private mutating func startFence(_ mark: UInt8, in container: Int) -> Start {
    var end = nextStart
    while byte(at: end) == mark { end += 1 }
    let length = end - nextStart
    let info = MarkupByte.trimmed(bytes[end..<lineEnd])
    guard length >= 3, mark != MarkupByte.backtick || !info.contains(MarkupByte.backtick) else { return .none }
    let fenceIndent = indent
    let word = info.prefix { !MarkupByte.isBlank($0) && $0 != UInt8(ascii: "{") && $0 != UInt8(ascii: ",") }
    let code = open(.code(language: String(decoding: word, as: UTF8.self)), in: container)
    nodes[code].end = .fence(byte: mark, length: length, indent: fenceIndent)
    return .finished
  }

  private mutating func startMath(in container: Int) -> Start {
    guard byte(at: nextStart + 1) == UInt8(ascii: "$") else { return .none }
    let rest = MarkupByte.trimmed(bytes[nextStart + 2..<lineEnd])
    let isWhole = rest.count > 2 && rest.reversed().starts(with: "$$".utf8)
    guard isWhole || (!rest.contains(UInt8(ascii: "$")) && lastMathEnd > nextStart + 1) else { return .none }
    let math = open(.math, in: container)
    addLine(isWhole ? rest.dropLast(2) : rest, to: math, skipsBlank: true)
    if isWhole { close(math) }
    return .finished
  }

  /// A setext heading's underline or the second line of a table.
  private mutating func startUnderlined(_ paragraph: Int, _ first: UInt8) -> Start? {
    if first == UInt8(ascii: "=") || first == UInt8(ascii: "-") {
      var end = nextStart
      while byte(at: end) == first { end += 1 }
      if bytes[end..<lineEnd].allSatisfy(MarkupByte.isBlank) {
        takeDefinitions(from: paragraph)
        guard !MarkupByte.isBlank(nodes[paragraph].text[...]) else { return nil }
        nodes[paragraph].kind = .heading(first == UInt8(ascii: "=") ? 1 : 2)
        nodes[paragraph].text = Array(MarkupByte.trimmed(nodes[paragraph].text[...]))
        close(paragraph)
        return .finished
      }
    }
    guard first == UInt8(ascii: "|") || first == UInt8(ascii: "-") || first == UInt8(ascii: ":"), let header = nodes[paragraph].lineStarts.last,
      let count = MarkdownTable.columns(inDelimiterRow: bytes[nextStart..<lineEnd]), MarkdownTable.cells(of: nodes[paragraph].text[header...]).count == count
    else { return nil }
    let row = Array(nodes[paragraph].text[header...])
    let parent = nodes[paragraph].parent
    if header == 0 {
      nodes[paragraph].kind = .table
      return .finished
    }
    nodes[paragraph].text.removeSubrange((header - 1)...)
    close(paragraph)
    let table = open(.table, in: parent)
    addLine(row[...], to: table)
    return .finished
  }

  private func isRule(_ first: UInt8) -> Bool {
    guard first == UInt8(ascii: "-") || first == UInt8(ascii: "*") || first == UInt8(ascii: "_") else { return false }
    var count = 0
    for byte in bytes[nextStart..<lineEnd] {
      if byte == first { count += 1 } else if !MarkupByte.isBlank(byte) { return false }
    }
    return count >= 3
  }

  private mutating func startItem(in container: Int, interruptsParagraph: Bool) -> Start {
    var end = nextStart
    let isOrdered = MarkupByte.isDigit(bytes[nextStart])
    if isOrdered {
      while end - nextStart < 9, byte(at: end).map(MarkupByte.isDigit) ?? false { end += 1 }
      guard byte(at: end) == UInt8(ascii: ".") || byte(at: end) == UInt8(ascii: ")") else { return .none }
      if interruptsParagraph, bytes.text(nextStart..<end) != "1" { return .none }
    } else {
      guard [UInt8(ascii: "-"), UInt8(ascii: "*"), UInt8(ascii: "+")].contains(bytes[nextStart]) else { return .none }
    }
    end += 1
    guard canNest(in: container), byte(at: end).map(MarkupByte.isBlank) ?? true else { return .none }
    let hasText = !bytes[end..<lineEnd].allSatisfy(MarkupByte.isBlank)
    guard hasText || !interruptsParagraph else { return .none }
    let markerWidth = end - nextStart
    let markerIndent = indent
    advanceToText()
    advance(columns: markerWidth)
    findText()
    var padding = indent
    if !hasText || padding > 4 { padding = 1 }
    if hasText { advance(columns: padding) } else { advanceToText() }
    open(.item(isOrdered: isOrdered, width: markerIndent + markerWidth + padding), in: container)
    return .container
  }
}

// HTML and the containers it marks.

extension MarkdownBlocks {
  private mutating func startHTML(in container: Int, interruptsParagraph: Bool) -> Start {
    if let marker = MarkdownMarker.read(bytes[nextStart..<lineEnd]), marker.name != .bookmark, marker.name != .text { return start(marker, in: container) }
    if MarkupByte.has("</details>", at: nextStart, in: bytes), end(.details, in: container, length: 10) { return .finished }
    if MarkupByte.has("</aside>", at: nextStart, in: bytes), end(.aside, in: container, length: 8) { return .finished }
    if let start = startTagged(in: container) { return start }
    guard let end = htmlEnd(interruptsParagraph: interruptsParagraph) else { return .none }
    let html = open(.html, in: container)
    nodes[html].end = end
    addLine(bytes[nextStart..<lineEnd], to: html)
    if case .word(let word) = end, MarkdownScanner.find(word, in: nodes[html].text, from: 2) != nil { close(html) }
    return .finished
  }

  private func nearest(_ kind: Kind, from container: Int) -> Int? {
    var index = container
    while index > 0 {
      if nodes[index].kind == kind { return index }
      index = nodes[index].parent
    }
    return nil
  }

  private mutating func start(_ marker: MarkdownMarker, in container: Int) -> Start {
    switch (marker.name, marker.isEnd) {
    case (.columns, false), (.nested, false): if canNest(in: container) { open(marker.name == .columns ? .columns : .nested, in: container) }
    case (.column, false):
      guard let columns = nearest(.columns, from: container), canNest(in: columns) else { break }
      open(.column(share: marker.arguments.first.flatMap { Int($0) }), in: columns)
    case (.columns, true), (.nested, true):
      guard let started = nearest(marker.name == .columns ? .columns : .nested, from: container) else { break }
      closeAll(below: started)
      close(started)
    case (_, false):
      let leaf = open(.marker(marker), in: container)
      close(leaf)
    case (_, true): break
    }
    return .finished
  }

  private mutating func end(_ kind: Kind, in container: Int, length: Int) -> Bool {
    guard let started = nearest(kind, from: container) else { return false }
    let rest = MarkupByte.trimmed(bytes[nextStart + length..<lineEnd])
    closeAll(below: started)
    close(started)
    if !rest.isEmpty { addLine(rest, to: open(.paragraph, in: nodes[started].parent)) }
    return true
  }

  /// `<details>` and `<aside>`, whose content is Markdown up to their end tag. One that ends on its own line is HTML like any other.
  private mutating func startTagged(in container: Int) -> Start? {
    let isDetails = MarkupByte.has("<details", at: nextStart, in: bytes)
    guard isDetails || MarkupByte.has("<aside", at: nextStart, in: bytes), canNest(in: container), let tag = HTMLTokens.strictTag(at: nextStart, in: bytes), tag.end <= lineEnd,
      tag.tag == .details || tag.tag == .aside, !tag.isEnd
    else { return nil }
    let rest = tag.end..<lineEnd
    guard MarkdownScanner.find(isDetails ? "</details" : "</aside", in: Array(bytes[rest]), from: 0) == nil else { return nil }
    let index = open(isDetails ? .details : .aside, in: container)
    offset = tag.end
    column = 0
    findText()
    if isDetails { return readSummary(of: index) || isBlank ? .finished : .container }
    return isBlank ? .finished : .container
  }

  /// Takes a line, or what is left of it, for a toggle's title. False when the title is over and the line belongs to the content.
  private mutating func readSummary(of index: Int) -> Bool {
    switch nodes[index].summary {
    case .done: return false
    case .expected:
      if isBlank { return true }
      guard MarkupByte.has("<summary", at: nextStart, in: bytes), let tag = HTMLTokens.strictTag(at: nextStart, in: bytes), tag.tag == .summary, tag.end <= lineEnd else {
        nodes[index].summary = .done
        return false
      }
      nodes[index].summary = .open
      offset = tag.end
    case .open: nodes[index].text.append(MarkupByte.newline)
    }
    let line = Array(bytes[offset..<lineEnd])
    guard let end = MarkdownScanner.find("</summary>", in: line, from: 0) else {
      nodes[index].text += line
      return true
    }
    nodes[index].text += line[..<end]
    nodes[index].summary = .done
    offset += end + 10
    column = 0
    findText()
    return isBlank
  }

  /// Whether the line starts a block of HTML, and what ends it.
  private func htmlEnd(interruptsParagraph: Bool) -> End? {
    for (start, end) in [("<!--", "-->"), ("<?", "?>"), ("<![cdata[", "]]>")] as [(StaticString, StaticString)] where MarkupByte.has(start, at: nextStart, in: bytes) {
      return .word(end)
    }
    guard let next = byte(at: nextStart + 1) else { return nil }
    if next == UInt8(ascii: "!") { return byte(at: nextStart + 2).map(MarkupByte.isLetter) ?? false ? .word(">") : nil }
    let nameStart = next == UInt8(ascii: "/") ? nextStart + 2 : nextStart + 1
    var nameEnd = nameStart
    while byte(at: nameEnd).map(MarkupByte.isAlphanumeric) ?? false { nameEnd += 1 }
    guard nameEnd > nameStart, byte(at: nameEnd).map({ MarkupByte.isBlank($0) || $0 == UInt8(ascii: ">") || $0 == UInt8(ascii: "/") }) ?? true else { return nil }
    let tag = HTMLTag(name: bytes.text(nameStart..<nameEnd).lowercased())
    if next != UInt8(ascii: "/") {
      switch tag {
      case .script: return .word("</script>")
      case .style: return .word("</style>")
      case .pre: return .word("</pre>")
      case .textarea: return .word("</textarea>")
      case .table where nextStart < lastTableEnd: return .word("</table>")
      default: break
      }
    }
    if tag.isInline { return nil }
    if tag != .other { return .blankLine }
    guard !interruptsParagraph, let whole = HTMLTokens.strictTag(at: nextStart, in: bytes), whole.end <= lineEnd, bytes[whole.end..<lineEnd].allSatisfy(MarkupByte.isBlank) else {
      return nil
    }
    return .blankLine
  }

  fileprivate static func last(_ word: StaticString, in bytes: [UInt8]) -> Int {
    let first = word.utf8Start[0]
    var index = bytes.count - 1
    while index >= 0 {
      if bytes[index] == first, MarkupByte.has(word, at: index, in: bytes) { return index }
      index -= 1
    }
    return -1
  }
}

/// The rows of a table as GitHub writes them.
enum MarkdownTable {
  static func columns(inDelimiterRow line: ArraySlice<UInt8>) -> Int? {
    guard line.allSatisfy({ $0 == UInt8(ascii: "|") || $0 == UInt8(ascii: "-") || $0 == UInt8(ascii: ":") || MarkupByte.isBlank($0) }) else { return nil }
    let cells = cells(of: line)
    for cell in cells {
      var marks = cell[...]
      if marks.first == UInt8(ascii: ":") { marks.removeFirst() }
      if marks.last == UInt8(ascii: ":") { marks.removeLast() }
      guard !marks.isEmpty, marks.allSatisfy({ $0 == UInt8(ascii: "-") }) else { return nil }
    }
    return cells.count
  }

  /// The cells of a row, `\|` in them being a plain `|`.
  static func cells(of line: ArraySlice<UInt8>) -> [[UInt8]] {
    var line = MarkupByte.trimmed(line)
    if line.first == UInt8(ascii: "|") { line.removeFirst() }
    var cells = [[UInt8]]()
    var cell = [UInt8]()
    var index = line.startIndex
    var hasEnded = false
    while index < line.endIndex {
      let byte = line[index]
      hasEnded = false
      if byte == MarkupByte.backslash, index + 1 < line.endIndex {
        let next = line[index + 1]
        if next == UInt8(ascii: "|") { cell.append(next) } else { cell += [byte, next] }
        index += 2
        continue
      }
      if byte == UInt8(ascii: "|") {
        cells.append(Array(MarkupByte.trimmed(cell[...])))
        cell = []
        hasEnded = true
      } else {
        cell.append(byte)
      }
      index += 1
    }
    if !hasEnded || cells.isEmpty { cells.append(Array(MarkupByte.trimmed(cell[...]))) }
    return cells
  }
}
