import Foundation

nonisolated struct FormattedText: Equatable {
  let text: String
  let selection: Range<String.Index>

  /// `selected` counts characters from the start of `text`.
  init(_ text: String, selected: Range<Int>) {
    self.text = text
    selection = text.index(text.startIndex, offsetBy: selected.lowerBound)..<text.index(text.startIndex, offsetBy: selected.upperBound)
  }
}

/// What the editor's format bar writes, in the syntax `Docs/novel-format.md` describes.
nonisolated enum ChapterFormat: String, CaseIterable, Sendable {
  case bold
  case italic
  case strikethrough
  case table
  case systemPanel = "system-panel"
  case letter
  case messages
  case sceneBreak = "scene-break"
  case quote
  case list
  case footnote
  case authorsNote = "authors-note"

  static let inline: [ChapterFormat] = [.bold, .italic, .strikethrough]
  static let blocks: [ChapterFormat] = [.systemPanel, .table, .letter, .messages, .sceneBreak, .quote, .list, .footnote, .authorsNote]

  func applied(to text: String, over range: Range<String.Index>) -> FormattedText {
    switch self {
    case .bold: Self.toggling("**", in: text, over: range)
    case .italic: Self.toggling("*", in: text, over: range)
    case .strikethrough: Self.toggling("~~", in: text, over: range)
    case .table: Self.table(in: text, over: range)
    case .systemPanel: Self.fenced("system", title: String(localized: "Status", table: "Reader"), in: text, over: range)
    case .letter: Self.fenced("letter", title: String(localized: "Letter", table: "Reader"), in: text, over: range)
    case .messages:
      Self.fenced(
        "chat", title: String(localized: "Messages", table: "Reader"), placeholder: String(localized: "Name: Message", table: "Reader"), in: text, over: range)
    case .authorsNote: Self.fenced("note", title: String(localized: "Author’s note", table: "Reader"), in: text, over: range)
    case .sceneBreak: Self.inserting("***", into: text, at: range.upperBound)
    case .quote: Self.prefixing("> ", in: text, over: range)
    case .list: Self.prefixing("- ", in: text, over: range)
    case .footnote: Self.footnote(in: text, at: range.upperBound)
    }
  }

  /// Puts a block in a paragraph of its own after the line `index` is on, and the caret in the paragraph after it.
  static func inserting(_ block: String, into text: String, at index: String.Index) -> FormattedText {
    let line = text.lineRange(for: index..<index)
    let end = text[line].hasSuffix("\n") ? text.index(before: line.upperBound) : line.upperBound
    return replacing(end..<end, of: text, with: block, selecting: nil)
  }

  /// A fence inside a fence of the same length would close the outer one, so a panel goes after the panel the caret is in, and one put around others opens
  /// with more backticks than they do.
  private static func fenced(_ kind: String, title: String, placeholder: String = "", in text: String, over range: Range<String.Index>) -> FormattedText {
    let end = enclosingPanelEnd(at: range.lowerBound, in: text)
    guard end == nil, !range.isEmpty else {
      let opening = "```\(kind) \(title)\n"
      let target = end.map { $0..<$0 } ?? emptyLine(at: range.upperBound, in: text)
      return replacing(target, of: text, with: "\(opening)\(placeholder)\n```", selecting: opening.count..<(opening.count + placeholder.count))
    }
    let target = paragraphs(around: range.lowerBound..<(enclosingPanelEnd(at: range.upperBound, in: text) ?? range.upperBound), in: text)
    let longest = text[target].matches(of: /`+/).map(\.output.count).max() ?? 0
    let fence = String(repeating: "`", count: max(3, longest + 1))
    let opening = "\(fence)\(kind) "
    return replacing(target, of: text, with: "\(opening)\(title)\n\(text[target])\n\(fence)", selecting: opening.count..<(opening.count + title.count))
  }

  private static func table(in text: String, over range: Range<String.Index>) -> FormattedText {
    let name = String(localized: "Name", table: "Reader")
    let value = String(localized: "Value", table: "Reader")
    let block = "| \(name) | \(value) |\n| --- | --- |\n|  |  |"
    if let line = enclosedLine(at: range.upperBound, in: text) {
      return replacing(line, of: text, with: block, selecting: 2..<(2 + name.count), spacing: "\n")
    }
    return replacing(emptyLine(at: range.upperBound, in: text), of: text, with: block, selecting: 2..<(2 + name.count))
  }

  private static func toggling(_ marker: String, in text: String, over range: Range<String.Index>) -> FormattedText {
    let range = trimmed(range, in: text)
    let selected = String(text[range])
    let start = text.distance(from: text.startIndex, to: range.lowerBound)
    if isMarked(range, by: marker, in: text) {
      let outer = text.index(range.lowerBound, offsetBy: -marker.count)..<text.index(range.upperBound, offsetBy: marker.count)
      return FormattedText(text.replacingCharacters(in: outer, with: selected), selected: (start - marker.count)..<(start - marker.count + selected.count))
    }
    let lines = selected.split(separator: "\n", omittingEmptySubsequences: false).map { line in line.allSatisfy(\.isWhitespace) ? String(line) : marker + line + marker }
    let isOneLine = lines.count == 1
    let marked = selected.isEmpty ? marker + marker : lines.joined(separator: "\n")
    let inner = isOneLine ? (start + marker.count)..<(start + marker.count + selected.count) : start..<(start + marked.count)
    return FormattedText(text.replacingCharacters(in: range, with: marked), selected: inner)
  }

  /// One, two or three asterisks around the same words mean italic, bold or both, so a run of them counts and not its text.
  private static func isMarked(_ range: Range<String.Index>, by marker: String, in text: String) -> Bool {
    guard let character = marker.first else { return false }
    let before = text[..<range.lowerBound].reversed().prefix { $0 == character }.count
    let after = text[range.upperBound...].prefix { $0 == character }.count
    let run = min(before, after)
    return marker == "*" ? run % 2 == 1 : run >= marker.count
  }

  private static func prefixing(_ prefix: String, in text: String, over range: Range<String.Index>) -> FormattedText {
    let target = range.isEmpty ? emptyLine(at: range.upperBound, in: text) : paragraphs(around: range, in: text)
    let lines = text[target].split(separator: "\n", omittingEmptySubsequences: false).map { prefix + $0 }
    let block = lines.joined(separator: "\n")
    return replacing(target, of: text, with: block, selecting: (range.isEmpty ? block.count : 0)..<block.count)
  }

  private static func footnote(in text: String, at index: String.Index) -> FormattedText {
    let used = Set(text.matches(of: /\[\^(\d+)\]/).compactMap { Int($0.output.1) })
    let number = (1...).first { !used.contains($0) } ?? 1
    var marked = text
    marked.insert(contentsOf: "[^\(number)]", at: index)
    let body = marked.replacing(/\s+$/, with: "")
    let result = "\(body)\n\n[^\(number)]: "
    return FormattedText(result, selected: result.count..<result.count)
  }

  private static func replacing(_ range: Range<String.Index>, of text: String, with block: String, selecting selected: Range<Int>?, spacing: String = "\n\n") -> FormattedText {
    let before = text[..<range.lowerBound].replacing(/\s+$/, with: "")
    let after = text[range.upperBound...].replacing(/^\s+/, with: "")
    let head = before.isEmpty ? "" : before + spacing
    let result = head + block + spacing + after
    let start = head.count
    let caret = start + block.count + spacing.count
    return FormattedText(result, selected: selected.map { ($0.lowerBound + start)..<($0.upperBound + start) } ?? caret..<caret)
  }

  /// Where a block starts when nothing is selected: the line the caret is on when it is blank, and the end of that line when it is not.
  private static func emptyLine(at index: String.Index, in text: String) -> Range<String.Index> {
    let line = lineContent(at: index, in: text)
    return text[line].allSatisfy(\.isWhitespace) ? line : line.upperBound..<line.upperBound
  }

  /// The blank line of a panel the caret is on, where a table joins the panel and not the paragraphs around it.
  private static func enclosedLine(at index: String.Index, in text: String) -> Range<String.Index>? {
    enclosingPanelEnd(at: index, in: text) == nil ? nil : emptyLine(at: index, in: text)
  }

  /// The end of the line that closes the panel `index` is in; nil outside a panel and in one never closed.
  private static func enclosingPanelEnd(at index: String.Index, in text: String) -> String.Index? {
    var fence: String?
    var start = text.startIndex
    while start < text.endIndex {
      let line = lineContent(at: start, in: text)
      let content = text[line].drop { $0 == " " || $0 == "\t" }
      let marker = String(content.prefix { $0 == "`" })
      if let open = fence {
        if marker.count >= open.count, content.dropFirst(marker.count).allSatisfy(\.isWhitespace) {
          if index <= line.upperBound { return line.upperBound }
          fence = nil
        }
      } else if line.upperBound >= index {
        guard marker.count >= 3, index > line.lowerBound else { return nil }
        fence = marker
      } else if marker.count >= 3 {
        fence = marker
      }
      start = text.lineRange(for: line).upperBound
    }
    return nil
  }

  private static func paragraphs(around range: Range<String.Index>, in text: String) -> Range<String.Index> {
    lineContent(at: range.lowerBound, in: text).lowerBound..<lineContent(at: range.upperBound, in: text).upperBound
  }

  private static func lineContent(at index: String.Index, in text: String) -> Range<String.Index> {
    let line = text.lineRange(for: index..<index)
    return line.lowerBound..<(text[line].hasSuffix("\n") ? text.index(before: line.upperBound) : line.upperBound)
  }

  private static func trimmed(_ range: Range<String.Index>, in text: String) -> Range<String.Index> {
    var range = range
    while !range.isEmpty, text[range.lowerBound].isWhitespace { range = text.index(after: range.lowerBound)..<range.upperBound }
    while !range.isEmpty, text[text.index(before: range.upperBound)].isWhitespace { range = range.lowerBound..<text.index(before: range.upperBound) }
    return range
  }
}
