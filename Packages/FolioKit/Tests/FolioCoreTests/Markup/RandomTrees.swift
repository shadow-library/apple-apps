import Foundation
import ShadowTestSupport

@testable import FolioCore

/// Random blocks for round trips through a format, holding only what that format can say.
struct RandomTrees {
  enum Format {
    case markdown
    case html
  }

  static let words = [
    "*", "**", "_", "__", "~", "~~", "=", "==", "===", "`", "``", "[", "]", "[x]", "[ ]", "[a](b)", "](", "[[b]]", "![", "!", "(", ")", "<", ">", "<b>", "</u>", "<!--", "-->",
    "<br>",
    "&", "&amp;", "&#65;", "\\", "\\*", "#", "##", "1.", "2)", "12", "-", "--", "---", "+", "|", "||", "|--|", "\\|", "$", "$$", "$a_1$", ":", "::", "^", "\"", "'", "/", ",", ".",
    "?",
    "{", "}", "%", "[TOC]", "[^1]:", "[a]:", "<div>", "<details>", "a", "word", "Hello", "snake_case", "2*3", "a_b_", "x", "é", "ß", "日本語", "👍🏽", "👨‍👩‍👧", "\u{301}", "\u{A0}", "«", "“",
    "—", "…",
  ]
  static let gaps = ["", "", " ", " ", " ", "  "]

  var generator: SeededGenerator
  let format: Format
  private var left: Int

  init(_ generator: SeededGenerator, _ format: Format, blocks: Int = 14) {
    self.generator = generator
    self.format = format
    left = blocks
  }

  // Text.

  mutating func text(breaks: Bool = true, links: Bool = true, spans: ClosedRange<Int> = 0...5) -> RichText {
    var result = [InlineSpan]()
    for _ in 0..<generator.int(in: spans) {
      var words = ""
      for _ in 0..<generator.int(in: 1...4) {
        words += generator.pick(from: Self.words) + generator.pick(from: Self.gaps)
        if breaks, generator.chance(0.06) { words += "\n" }
      }
      let style = style(links: links)
      result.append(InlineSpan(style.isMention ? words.split(whereSeparator: \.isWhitespace).joined(separator: " ") : words, style))
    }
    return Self.tidy(RichText(result), format)
  }

  private mutating func style(links: Bool) -> InlineStyle {
    var style = InlineStyle.plain
    guard generator.chance(0.7) else { return style }
    for mark in [TextMarks.bold, .italic, .underline, .strikethrough, .code] where generator.chance(0.25) { style.marks.insert(mark) }
    if generator.chance(0.15) { style.highlight = .yellow }
    if format == .html {
      if generator.chance(0.2) { style.color = generator.pick(from: FolioColor.allCases) }
      if generator.chance(0.1) { style.highlight = generator.pick(from: FolioColor.allCases) }
    }
    guard links, generator.chance(0.2) else { return style }
    switch generator.int(in: 0...3) {
    case 0: style.target = .page(MarkupWorld.page)
    case 1: style.target = .block(MarkupWorld.page, MarkupWorld.block)
    case 2 where format == .html: style.target = .date(DateValue(CivilDate(dayNumber: generator.int(in: 0...30_000)), minute: generator.chance(0.5) ? 570 : nil))
    default:
      style.target = .url(
        generator.pick(from: ["https://example.com/a_b*c?x=1&amp;y=2", "https://example.com/(a", "mailto:a@example.com", "https://example.com/a b|c\\d<e>", "notes/page.txt"]))
    }
    return style
  }

  /// Without what neither format keeps: white space around a text and around its line breaks, and in Markdown the styles of white space.
  static func tidy(_ text: RichText, _ format: Format) -> RichText {
    let lines = text.lines().map { line in line.trimmed { $0 == " " } }
    let joined = lines.enumerated().flatMap { index, line in (index > 0 ? [InlineSpan("\n")] : []) + line.spans }
    return settled(RichText(joined), format)
  }

  static func settled(_ text: RichText, _ format: Format) -> RichText {
    var spans = [InlineSpan]()
    for span in text.spans {
      guard !span.style.isMention, !span.style.marks.contains(.code) else {
        // A break in code reads back as code; what matters is that it is a break.
        spans.append(span)
        continue
      }
      for character in span.text {
        var style = span.style
        if character == "\n" { style = InlineStyle(target: style.target) }
        if character == " ", format == .markdown { style = InlineStyle(marks: style.marks.intersection(.underline), target: style.target) }
        spans.append(InlineSpan(String(character), style))
      }
    }
    return RichText(spans)
  }

  // Blocks.

  mutating func branches(depth: Int = 0) -> [BlockBranch] {
    var result = [BlockBranch]()
    for _ in 0..<generator.int(in: depth == 0 ? 1...6 : 0...3) where left > 0 {
      left -= 1
      result.append(branch(depth: depth))
    }
    return result
  }

  private mutating func children(_ depth: Int, _ chance: Double) -> [BlockBranch] { depth < 4 && generator.chance(chance) ? branches(depth: depth + 1) : [] }

  private func block(_ type: BlockType, _ text: RichText = .empty) -> Block { Block(id: .new(), type, text) }

  private mutating func caption() -> RichText {
    let words = generator.chance(0.5) ? text(breaks: false, links: false, spans: 1...2) : .empty
    return words.isBlank ? .empty : words
  }

  private mutating func branch(depth: Int) -> BlockBranch {
    switch generator.int(in: 0...19) {
    case 0...4: return BlockBranch(block(.paragraph, text()), children(depth, 0.15))
    case 5:
      var heading = block(generator.pick(from: [.heading1, .heading2, .heading3]), text(breaks: generator.chance(0.2)))
      heading.attributes.isToggleable = generator.chance(0.3)
      return BlockBranch(heading, children(depth, 0.3))
    case 6, 7: return BlockBranch(block(.bulleted, text()), children(depth, 0.5))
    case 8: return BlockBranch(block(.numbered, text()), children(depth, 0.5))
    case 9:
      var todo = block(.todo, text())
      todo.isChecked = generator.chance(0.5)
      return BlockBranch(todo, children(depth, 0.5))
    case 10: return BlockBranch(block(.toggle, text()), children(depth, 0.8))
    case 11: return BlockBranch(block(.quote, text()), children(depth, 0.4))
    case 12:
      var callout = block(.callout, text())
      callout.attributes.color = generator.chance(0.8) ? generator.pick(from: FolioColor.allCases) : nil
      callout.attributes.icon = generator.pick(from: [nil, .emoji("🔥"), .emoji("💡"), .symbol("star.fill", nil), .symbol("bolt", .red)])
      return BlockBranch(callout, children(depth, 0.4))
    case 13:
      let lines = (0..<generator.int(in: 0...4)).map { _ in
        generator.pick(from: ["", "  ", "let a = 1", "    indented", "```", "~~~~", "<b>&amp;</b>", "- x", "> y", "\ttab ", "</code></pre>"])
      }
      var code = block(.code, RichText(lines.joined(separator: "\n")))
      code.attributes.language = generator.pick(from: [nil, "swift", "c++"])
      return BlockBranch(code)
    case 14: return table()
    case 15: return linked()
    case 16 where depth < 3:
      let columns = (0..<generator.int(in: 2...3)).map { _ in
        var column = block(.column)
        column.attributes.columnPermille = generator.chance(0.5) ? generator.int(in: 100...900) : nil
        return BlockBranch(column, branches(depth: depth + 1))
      }
      return BlockBranch(block(.columns), columns)
    case 17: return BlockBranch(block(.contents))
    default: return BlockBranch(block(.divider))
    }
  }

  private mutating func table() -> BlockBranch {
    var table = block(.table)
    table.attributes.tableColumns = (0..<generator.int(in: 1...4)).map { TableColumn(id: "c\($0 + 1)") }
    table.attributes.hasHeaderRow = generator.chance(0.6)
    if format == .html {
      table.attributes.hasHeaderColumn = generator.chance(0.3)
      table.attributes.caption = caption()
    }
    var rows = [BlockBranch]()
    for index in 0..<generator.int(in: 2...4) {
      var row = block(.tableRow)
      for column in table.attributes.tableColumns {
        let cell = index == 0 ? text(spans: 1...2) + "h" : text()
        if !cell.isEmpty { row.attributes.cells[column.id] = cell }
      }
      rows.append(BlockBranch(row))
    }
    return BlockBranch(table, rows)
  }

  private mutating func linked() -> BlockBranch {
    switch generator.int(in: 0...3) {
    case 0:
      var link = block(.pageLink)
      link.attributes.page = MarkupWorld.page
      return BlockBranch(link)
    case 1:
      var bookmark = block(.bookmark)
      bookmark.attributes.url = "https://example.com/a_(b)?c=1&d=2"
      bookmark.attributes.linkTitle = generator.pick(from: [nil, "A *title* [x]", "Plain"])
      bookmark.attributes.linkSummary = generator.pick(from: [nil, "It's a \"summary\" & more \\ here"])
      if format == .html { bookmark.attributes.caption = caption() }
      return BlockBranch(bookmark)
    case 2:
      var file = block(.file)
      file.attributes.file = MarkupWorld.file("My Report.pdf")
      file.attributes.caption = caption()
      return BlockBranch(file)
    default:
      var image = block(.image)
      image.attributes.file = MarkupWorld.file("photo (1).png")
      image.attributes.caption = caption()
      if generator.chance(0.3) { image.attributes.url = "https://example.com/" }
      if format == .html, generator.chance(0.3) { image.attributes.widthPermille = generator.int(in: 100...900) }
      return BlockBranch(image)
    }
  }
}

extension [BlockBranch] {
  /// The same blocks with every text as it is compared.
  func settled(_ format: RandomTrees.Format) -> [BlockBranch] {
    map { branch in
      var block = branch.block
      block.text = RandomTrees.settled(block.text, format)
      for (id, cell) in block.attributes.cells { block.attributes.cells[id] = RandomTrees.settled(cell, format) }
      if !block.attributes.caption.isEmpty { block.attributes.caption = RandomTrees.settled(block.attributes.caption, format) }
      return BlockBranch(block, branch.children.settled(format))
    }
  }
}

struct OutlineMismatch: Error, CustomStringConvertible {
  let wanted: String
  let found: String
  let text: String

  /// Nil when both are the same.
  init?(_ wanted: [BlockBranch], _ found: [BlockBranch], _ text: String) {
    (self.wanted, self.found, self.text) = (outline(wanted), outline(found), text)
    if self.wanted == self.found { return nil }
  }

  var description: String {
    let (first, second) = (wanted.split(separator: "\n"), found.split(separator: "\n"))
    let index = zip(first, second).enumerated().first { $0.element.0 != $0.element.1 }?.offset ?? min(first.count, second.count)
    func line(_ lines: [Substring]) -> Substring { index < lines.count ? lines[index] : "nothing" }
    return "line \(index) was\n\(line(first))\nand is\n\(line(second))\nin\n\(text)"
  }
}
