import Foundation

struct BlockParser {
  static let maxDepth = 4
  static let maxHeadingLevel = 6
  static let maxListNumberDigits = 9

  static let maxFootnoteLabel = 32
  static let maxTableColumns = 24
  static let maxSenderLength = 40

  let localImageIDs: Set<String>
  let footnotes: [String: Int]
  var keepsLineBreaks = false

  private var insidePanel: BlockParser {
    var parser = self
    parser.keepsLineBreaks = true
    return parser
  }

  private func inline(_ text: String) -> [InlineRun] {
    InlineParser.parse(text, footnotes: footnotes)
  }

  private func inline(_ lines: [String]) -> [InlineRun] {
    inline(Self.joined(lines, keepingBreaks: keepsLineBreaks))
  }

  func blocks(from lines: [String], depth: Int) -> [Block] {
    var blocks = [Block]()
    var paragraph = [String]()
    var index = 0

    func flush() {
      guard !paragraph.isEmpty else { return }
      let runs = inline(paragraph)
      paragraph.removeAll(keepingCapacity: true)
      if !runs.isEmpty { blocks.append(.paragraph(runs)) }
    }

    while index < lines.count {
      let line = lines[index]
      let text = Self.stripIndent(line)
      if Self.isBlank(line) {
        flush()
        index += 1
      } else if let fence = Self.fence(text) {
        flush()
        index = fenced(lines, from: index, fence: fence, depth: depth, into: &blocks)
      } else if Self.isThematicBreak(text) {
        flush()
        blocks.append(.thematicBreak)
        index += 1
      } else if let heading = Self.heading(text) {
        flush()
        let runs = inline(heading.content)
        if !runs.isEmpty { blocks.append(.heading(level: heading.level, runs: runs)) }
        index += 1
      } else if text.hasPrefix(">") {
        flush()
        index = quote(lines, from: index, depth: depth, into: &blocks)
      } else if let marker = Self.listMarker(text), paragraph.isEmpty || marker.interruptsParagraph {
        flush()
        let parsed = list(lines, from: index, first: marker, depth: 0)
        if let list = parsed.list { blocks.append(.list(list)) }
        index = parsed.end
      } else if let image = imageBlock(text) {
        flush()
        blocks.append(.image(image))
        index += 1
      } else if let table = table(lines, from: index) {
        flush()
        blocks.append(.table(table.block))
        index = table.end
      } else if depth == 0, let definition = Self.footnoteDefinition(line), let number = footnotes[definition.label] {
        flush()
        index = footnote(lines, from: index, number: number, content: definition.content, into: &blocks)
      } else {
        paragraph.append(text)
        index += 1
      }
    }
    flush()
    return blocks
  }

  private func fenced(_ lines: [String], from start: Int, fence: Fence, depth: Int, into blocks: inout [Block]) -> Int {
    var body = [String]()
    var index = start + 1
    while index < lines.count {
      let text = Self.stripIndent(lines[index])
      index += 1
      if fence.closes(text) { break }
      body.append(lines[index - 1])
    }
    guard depth < Self.maxDepth, let kind = fence.language.flatMap({ PanelBlock.Kind(rawValue: $0.lowercased()) }) else {
      blocks.append(.codeBlock(language: fence.language, text: ((fence.title.map { [$0] } ?? []) + body).joined(separator: "\n")))
      return index
    }
    let title = fence.title.map { inline($0).plainText }.flatMap { $0.isEmpty ? nil : $0 }
    let content = kind == .chat ? messages(body) : insidePanel.blocks(from: body, depth: depth + 1)
    if title != nil || !content.isEmpty { blocks.append(.panel(PanelBlock(kind: kind, title: title, blocks: content))) }
    return index
  }

  private func messages(_ lines: [String]) -> [Block] {
    lines.compactMap { line in
      let text = line.trimmingCharacters(in: .whitespaces)
      guard let colon = text.firstIndex(where: { $0 == ":" || $0 == "：" }), text.distance(from: text.startIndex, to: colon) <= Self.maxSenderLength else {
        let runs = inline(text)
        return runs.isEmpty ? nil : .paragraph(runs)
      }
      let rest = text[text.index(after: colon)...]
      let sender = inline(String(text[..<colon])).plainText
      guard !sender.isEmpty, rest.isEmpty || rest.first?.isWhitespace == true || text[colon] == "：" else { return .paragraph(inline(text)) }
      let message = inline(rest.trimmingCharacters(in: .whitespaces))
      return .paragraph([.strong([.text(sender + ":")])] + (message.isEmpty ? [] : [.text(" ")] + message))
    }
  }

  private func footnote(_ lines: [String], from start: Int, number: Int, content: String, into blocks: inout [Block]) -> Int {
    var body = [content]
    var index = start + 1
    while index < lines.count, !Self.isBlank(lines[index]), Self.footnoteDefinition(lines[index]) == nil {
      let text = Self.stripIndent(lines[index])
      guard !Self.interruptsParagraph(text) else { break }
      body.append(text)
      index += 1
    }
    let runs = inline(body)
    if !runs.isEmpty { blocks.append(.footnote(FootnoteBlock(number: number, runs: runs))) }
    return index
  }

  private func table(_ lines: [String], from start: Int) -> (block: TableBlock, end: Int)? {
    guard start + 1 < lines.count, lines[start].contains("|"), let alignments = Self.tableAlignments(lines[start + 1]) else { return nil }
    let header = Self.tableCells(lines[start])
    guard header.count == alignments.count, header.count <= Self.maxTableColumns else { return nil }
    var rows = [[[InlineRun]]]()
    var index = start + 2
    while index < lines.count, lines[index].contains("|"), !Self.interruptsParagraph(Self.stripIndent(lines[index])) {
      rows.append(Self.tableCells(lines[index]).prefix(alignments.count).map(inline))
      index += 1
    }
    return (TableBlock(alignments: alignments, header: header.map(inline), rows: rows), index)
  }

  static func tableAlignments(_ line: String) -> [TableBlock.Alignment]? {
    guard line.contains("-"), line.contains("|"), line.allSatisfy({ " \t|:-".contains($0) }) else { return nil }
    var alignments = [TableBlock.Alignment]()
    for cell in tableCells(line) {
      let dashes = cell.drop(while: { $0 == ":" }).prefix(while: { $0 == "-" })
      let opens = cell.hasPrefix(":")
      let closes = cell.hasSuffix(":")
      guard !dashes.isEmpty, cell.count == dashes.count + (opens ? 1 : 0) + (closes ? 1 : 0) else { return nil }
      alignments.append(opens && closes ? .center : opens ? .leading : closes ? .trailing : .natural)
    }
    return alignments
  }

  static func tableCells(_ line: String) -> [String] {
    var text = Substring(line.trimmingCharacters(in: .whitespaces))
    if text.hasPrefix("|") { text = text.dropFirst() }
    var cells = [String]()
    var cell = ""
    var isEscaped = false
    var endsOpen = true
    for character in text {
      endsOpen = true
      if isEscaped {
        cell += character == "|" ? "|" : "\\" + String(character)
        isEscaped = false
      } else if character == "\\" {
        isEscaped = true
      } else if character == "|" {
        cells.append(cell.trimmingCharacters(in: .whitespaces))
        cell = ""
        endsOpen = false
      } else {
        cell.append(character)
      }
    }
    if isEscaped { cell += "\\" }
    if endsOpen { cells.append(cell.trimmingCharacters(in: .whitespaces)) }
    return cells
  }

  private func quote(_ lines: [String], from start: Int, depth: Int, into blocks: inout [Block]) -> Int {
    var inner = [String]()
    var index = start
    while index < lines.count {
      let text = Self.stripIndent(lines[index])
      guard text.hasPrefix(">") else { break }
      var rest = text.dropFirst()
      if rest.first == " " { rest = rest.dropFirst() }
      inner.append(String(rest))
      index += 1
    }
    guard depth < Self.maxDepth else {
      let runs = inline(inner.filter { !Self.isBlank($0) })
      if !runs.isEmpty { blocks.append(.blockquote([.paragraph(runs)])) }
      return index
    }
    let content = self.blocks(from: inner, depth: depth + 1)
    if !content.isEmpty { blocks.append(.blockquote(content)) }
    return index
  }

  private func list(_ lines: [String], from start: Int, first: ListMarker, depth: Int) -> (list: ListBlock?, end: Int) {
    let base = Self.indent(lines[start])
    var items = [(text: [String], lists: [ListBlock])]()
    var index = start
    while index < lines.count {
      let line = lines[index]
      let text = Self.stripIndent(line)
      if let marker = Self.listMarker(text), !Self.isThematicBreak(text) {
        let indent = Self.indent(line)
        if indent < base, depth > 0 { break }
        if indent >= base + 2, depth + 1 < Self.maxDepth, !items.isEmpty {
          let nested = list(lines, from: index, first: marker, depth: depth + 1)
          if let list = nested.list { items[items.count - 1].lists.append(list) }
          index = nested.end
          continue
        }
        guard marker.isOrdered == first.isOrdered else { break }
        items.append(([marker.content], []))
        index += 1
        continue
      }
      if Self.isBlank(line) {
        var next = index
        while next < lines.count, Self.isBlank(lines[next]) { next += 1 }
        guard next < lines.count, continuesList(lines[next], first: first, base: base, depth: depth) else { break }
        index = next
        continue
      }
      guard !items.isEmpty, items[items.count - 1].lists.isEmpty, !Self.interruptsParagraph(text) else { break }
      items[items.count - 1].text.append(text)
      index += 1
    }
    let parsed = items.map { ListItem(inline($0.text), lists: $0.lists) }.filter { !$0.runs.isEmpty || !$0.lists.isEmpty }
    return (parsed.isEmpty ? nil : ListBlock(isOrdered: first.isOrdered, start: first.number, items: parsed), index)
  }

  private func continuesList(_ line: String, first: ListMarker, base: Int, depth: Int) -> Bool {
    let text = Self.stripIndent(line)
    guard let marker = Self.listMarker(text), !Self.isThematicBreak(text) else { return false }
    let indent = Self.indent(line)
    if indent < base, depth > 0 { return false }
    return marker.isOrdered == first.isOrdered || (indent >= base + 2 && depth + 1 < Self.maxDepth)
  }

  private func imageBlock(_ text: String) -> ImageBlock? {
    guard text.hasPrefix("![") else { return nil }
    let scalars = Array(text.unicodeScalars)
    guard let match = InlineParser.matchLink(in: scalars, bracketAt: 1), match.end == scalars.count else { return nil }
    let alt = inline(String(String.UnicodeScalarView(scalars[match.label]))).plainText
    return ImageBlock(source: resolve(match.destination), alt: alt)
  }

  func resolve(_ reference: String) -> ImageSource {
    let trimmed = reference.trimmingCharacters(in: .whitespacesAndNewlines)
    let name = trimmed.split(separator: "/").last.map(String.init) ?? trimmed
    let stem = name.split(separator: ".", omittingEmptySubsequences: false).dropLast().joined(separator: ".")
    let lowered = trimmed.lowercased()
    if lowered.hasPrefix("//") || lowered.contains("://") || lowered.hasPrefix("data:") { return .remote(trimmed) }
    var path = Substring(trimmed)
    while let step = ["../", "./", "/"].first(where: path.hasPrefix) { path = path.dropFirst(step.count) }
    for candidate in [trimmed, String(path), name, stem] where !candidate.isEmpty && localImageIDs.contains(candidate) { return .local(id: candidate) }
    return .missing(trimmed)
  }

  static func isBlank(_ line: String) -> Bool {
    line.allSatisfy(\.isWhitespace)
  }

  static func stripIndent(_ line: String) -> String {
    String(line.drop(while: { $0 == " " || $0 == "\t" }))
  }

  static func joined(_ lines: [String], keepingBreaks: Bool = false) -> String {
    var result = ""
    var previousBreaks = false
    for (offset, raw) in lines.enumerated() {
      let trailingBackslashes = raw.reversed().prefix(while: { $0 == "\\" }).count
      let breaksOnBackslash = trailingBackslashes % 2 == 1
      let breaks = keepingBreaks || raw.hasSuffix("  ") || breaksOnBackslash
      var text = raw
      if breaksOnBackslash { text.removeLast() }
      text = text.trimmingCharacters(in: .whitespaces)
      defer { previousBreaks = breaks }
      guard offset > 0 else {
        result = text
        continue
      }
      if previousBreaks {
        result += "\n" + text
      } else if let last = result.last, let first = text.first, CJK.isWide(last), CJK.isWide(first) {
        result += text
      } else {
        result += " " + text
      }
    }
    return result
  }
}
