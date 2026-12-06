import Foundation

struct BlockParser {
  static let maxDepth = 4
  static let maxHeadingLevel = 6
  static let maxListNumberDigits = 9

  let localImageIDs: Set<String>

  func blocks(from lines: [String], depth: Int) -> [Block] {
    var blocks = [Block]()
    var paragraph = [String]()
    var index = 0

    func flush() {
      guard !paragraph.isEmpty else { return }
      let runs = InlineParser.parse(Self.joined(paragraph))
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
        index = codeBlock(lines, from: index, fence: fence, into: &blocks)
      } else if Self.isThematicBreak(text) {
        flush()
        blocks.append(.thematicBreak)
        index += 1
      } else if let heading = Self.heading(text) {
        flush()
        let runs = InlineParser.parse(heading.content)
        if !runs.isEmpty { blocks.append(.heading(level: heading.level, runs: runs)) }
        index += 1
      } else if text.hasPrefix(">") {
        flush()
        index = quote(lines, from: index, depth: depth, into: &blocks)
      } else if let marker = Self.listMarker(text), paragraph.isEmpty || marker.interruptsParagraph {
        flush()
        index = list(lines, from: index, first: marker, into: &blocks)
      } else if let image = imageBlock(text) {
        flush()
        blocks.append(.image(image))
        index += 1
      } else {
        paragraph.append(text)
        index += 1
      }
    }
    flush()
    return blocks
  }

  private func codeBlock(_ lines: [String], from start: Int, fence: Fence, into blocks: inout [Block]) -> Int {
    var body = [String]()
    var index = start + 1
    while index < lines.count {
      let text = Self.stripIndent(lines[index])
      index += 1
      if fence.closes(text) { break }
      body.append(lines[index - 1])
    }
    blocks.append(.codeBlock(language: fence.language, text: body.joined(separator: "\n")))
    return index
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
      let runs = InlineParser.parse(Self.joined(inner.filter { !Self.isBlank($0) }))
      if !runs.isEmpty { blocks.append(.blockquote([.paragraph(runs)])) }
      return index
    }
    let content = self.blocks(from: inner, depth: depth + 1)
    if !content.isEmpty { blocks.append(.blockquote(content)) }
    return index
  }

  private func list(_ lines: [String], from start: Int, first: ListMarker, into blocks: inout [Block]) -> Int {
    var items = [[String]]()
    var index = start
    while index < lines.count {
      let text = Self.stripIndent(lines[index])
      if let marker = Self.listMarker(text), marker.isOrdered == first.isOrdered, !Self.isThematicBreak(text) {
        items.append([marker.content])
        index += 1
        continue
      }
      if Self.isBlank(lines[index]) {
        var next = index
        while next < lines.count, Self.isBlank(lines[next]) { next += 1 }
        guard next < lines.count, let marker = Self.listMarker(Self.stripIndent(lines[next])), marker.isOrdered == first.isOrdered,
          !Self.isThematicBreak(Self.stripIndent(lines[next]))
        else { break }
        index = next
        continue
      }
      guard !items.isEmpty, !Self.interruptsParagraph(text) else { break }
      items[items.count - 1].append(text)
      index += 1
    }
    let runs = items.map { InlineParser.parse(Self.joined($0)) }.filter { !$0.isEmpty }
    if !runs.isEmpty { blocks.append(.list(ListBlock(isOrdered: first.isOrdered, start: first.number, items: runs))) }
    return index
  }

  private func imageBlock(_ text: String) -> ImageBlock? {
    guard text.hasPrefix("![") else { return nil }
    let scalars = Array(text.unicodeScalars)
    guard let match = InlineParser.matchLink(in: scalars, bracketAt: 1), match.end == scalars.count else { return nil }
    let alt = InlineParser.parse(String(String.UnicodeScalarView(scalars[match.label]))).plainText
    return ImageBlock(source: resolve(match.destination), alt: alt)
  }

  func resolve(_ reference: String) -> ImageSource {
    let trimmed = reference.trimmingCharacters(in: .whitespacesAndNewlines)
    let name = trimmed.split(separator: "/").last.map(String.init) ?? trimmed
    let stem = name.split(separator: ".", omittingEmptySubsequences: false).dropLast().joined(separator: ".")
    let lowered = trimmed.lowercased()
    if lowered.hasPrefix("//") || lowered.contains("://") || lowered.hasPrefix("data:") { return .remote(trimmed) }
    for candidate in [trimmed, name, stem] where !candidate.isEmpty && localImageIDs.contains(candidate) { return .local(id: candidate) }
    return .missing(trimmed)
  }

  static func isBlank(_ line: String) -> Bool {
    line.allSatisfy(\.isWhitespace)
  }

  static func stripIndent(_ line: String) -> String {
    String(line.drop(while: { $0 == " " || $0 == "\t" }))
  }

  static func joined(_ lines: [String]) -> String {
    var result = ""
    var previousBreaks = false
    for (offset, raw) in lines.enumerated() {
      let trailingBackslashes = raw.reversed().prefix(while: { $0 == "\\" }).count
      let breaksOnBackslash = trailingBackslashes % 2 == 1
      let breaks = raw.hasSuffix("  ") || breaksOnBackslash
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
