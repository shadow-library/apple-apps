import Foundation

enum CodeFence {
  /// The language of a line that is only the start of a code block, empty for none named.
  static func language(of text: RichText) -> String? {
    guard text.spans.count == 1, let match = text.plain.wholeMatch(of: /```([A-Za-z0-9+#._\-]{0,32})/) else { return nil }
    return match.output.1.lowercased()
  }
}

/// What the start of a line turns into once a space was typed after it.
enum LineShortcut: Equatable {
  case turn(BlockType, isChecked: Bool = false)
  case code(language: String)
  case divider

  /// Reads the text before the caret. A callout has no Markdown sign: `! ` is ours.
  init?(_ typed: String) {
    switch typed {
    case "# ": self = .turn(.heading1)
    case "## ": self = .turn(.heading2)
    case "### ": self = .turn(.heading3)
    case "- ", "* ", "+ ": self = .turn(.bulleted)
    case "1. ", "1) ": self = .turn(.numbered)
    case "[] ", "[ ] ": self = .turn(.todo)
    case "[x] ", "[X] ": self = .turn(.todo, isChecked: true)
    case "> ": self = .turn(.toggle)
    case "\" ", "\u{201C} ", "\u{201D} ": self = .turn(.quote)
    case "! ": self = .turn(.callout)
    // The system may have joined the first two hyphens into a dash.
    case "---", "\u{2014}-": self = .divider
    default:
      guard typed.last == " ", let language = CodeFence.language(of: RichText(String(typed.dropLast()))) else { return nil }
      self = .code(language: language)
    }
  }
}

/// Signs around words that become a style once the last one was typed.
struct InlineShortcut: Equatable {
  /// The words, without their signs.
  let content: Range<Int>
  /// Everything the signs and the words take up.
  let range: Range<Int>
  let marks: TextMarks
  let url: String?

  init?(_ text: RichText, caret: Int) {
    let line = Line(text, before: caret)
    guard let last = line.units.last else { return nil }
    let found: Self? =
      switch last {
      case "`": Self(line, sign: "`", marks: .code)
      case "*": Self(line, sign: "***", marks: [.bold, .italic]) ?? Self(line, sign: "**", marks: .bold) ?? Self(line, sign: "*", marks: .italic)
      case "_": Self(line, sign: "_", marks: .italic)
      case "~": Self(line, sign: "~~", marks: .strikethrough)
      case ")": Self(link: line)
      default: nil
      }
    guard let found else { return nil }
    self = found
  }

  private init(content: Range<Int>, range: Range<Int>, marks: TextMarks, url: String?) {
    self.content = content
    self.range = range
    self.marks = marks
    self.url = url
  }

  private init?(_ line: Line, sign: String, marks: TextMarks) {
    let sign = Array(sign.unicodeScalars)
    let units = line.units
    let end = units.count - sign.count
    guard end > sign.count, Array(units[end...]) == sign, units[end - 1] != sign[0], !line.isSpace(end - 1) else { return nil }
    var start = end - 1
    while start > 0, units[start - 1] != sign[0] { start -= 1 }
    guard start >= sign.count, Array(units[(start - sign.count)..<start]) == sign, !line.isSpace(start) else { return nil }
    let before = start - sign.count - 1
    // A sign more than asked for belongs to a longer one that is still being typed, and one inside a word is part of the word.
    if before >= 0, units[before] == sign[0] || (sign[0] != "`" && line.isWord(before)) { return nil }
    guard line.isPlain((start - sign.count)..<start), line.isPlain(end..<units.count) else { return nil }
    self.init(content: line.offset(start)..<line.offset(end), range: line.offset(start - sign.count)..<line.offset(units.count), marks: marks, url: nil)
  }

  private init?(link line: Line) {
    let units = line.units
    let end = units.count - 1
    guard let middle = (0..<end).last(where: { units[$0] == "]" && units[$0 + 1] == "(" }), let start = (0..<middle).last(where: { units[$0] == "[" }), start + 1 < middle,
      start == 0 || units[start - 1] != "!", !units[(start + 1)..<middle].contains("]"), line.isPlain(start..<(start + 1)), line.isPlain(middle..<units.count)
    else { return nil }
    let address = units[(middle + 2)..<end]
    guard address.count(where: { $0 == "(" }) == address.count(where: { $0 == ")" }) else { return nil }
    guard let url = LinkAddress.normalized(String(String.UnicodeScalarView(address))) else { return nil }
    self.init(content: line.offset(start + 1)..<line.offset(middle), range: line.offset(start)..<line.offset(units.count), marks: [], url: url)
  }

  /// The line up to the caret by Unicode scalars, in which the signs are always one unit and no character is cut.
  private struct Line {
    var units = [Unicode.Scalar]()
    private var offsets = [Int]()
    private var isStyled = [Bool]()

    init(_ text: RichText, before caret: Int) {
      var offset = 0
      for span in text.spans {
        let isStyled = span.style.marks.contains(.code) || span.style.target != nil
        for unit in span.text.unicodeScalars {
          guard offset < caret else { break }
          if unit == "\n" {
            (units, offsets, self.isStyled) = ([], [], [])
          } else {
            units.append(unit)
            offsets.append(offset)
            self.isStyled.append(isStyled)
          }
          offset += unit.utf16.count
        }
      }
      offsets.append(offset)
    }

    func offset(_ index: Int) -> Int { offsets[index] }
    func isSpace(_ index: Int) -> Bool { units[index].properties.isWhitespace }
    func isWord(_ index: Int) -> Bool { units[index].properties.isAlphabetic || units[index].properties.numericType != nil }
    /// Signs inside code, a link or a mention are its own.
    func isPlain(_ range: Range<Int>) -> Bool { !isStyled[range].contains(true) }
  }
}

extension EditorState {
  /// Turns the Markdown signs just typed before the caret into what they mean. Call it after a character the owner typed, not after pasting, deleting or while an
  /// input method is composing. It is a step of its own, so undoing it gives the characters back.
  @discardableResult
  public mutating func applyShortcut() -> EditorSelection? {
    guard case .text(let current) = selection, current.isCaret, let block = tree[current.place.block], block.type != .code, let text = tree.text(at: current.place) else {
      return nil
    }
    let caret = current.range.lowerBound
    if current.place == .text(block.id), let shortcut = lineShortcut(block, before: caret) { return apply(shortcut, to: block.id, after: caret) }
    guard let shortcut = InlineShortcut(text, caret: caret) else { return nil }
    let outside = text.typingStyle(over: shortcut.range.lowerBound..<shortcut.range.lowerBound)
    let styled = text.restyled(shortcut.content) { style in
      style.marks.formUnion(shortcut.marks)
      if let url = shortcut.url, !style.isMention { style.target = .url(url) }
    }
    let target = TextSelection(current.place, caret: shortcut.range.lowerBound + shortcut.content.count)
    let result = perform { tree in
      tree.setText(styled.replacing(shortcut.range, with: styled.slice(shortcut.content)), at: current.place)
      return .text(target)
    }
    // What is typed next stands outside the signs.
    if result != nil { caretStyle = CaretStyle(selection: target, style: outside) }
    return result
  }

  /// Paragraphs take every sign; a bulleted item takes the box of a to-do, since `- [ ] ` is how those are written.
  private func lineShortcut(_ block: Block, before caret: Int) -> LineShortcut? {
    guard caret <= 40, block.type == .paragraph || block.type == .bulleted else { return nil }
    let head = block.text.slice(0..<caret)
    guard head.spans.count == 1, head.spans[0].style.target == nil, !head.spans[0].style.marks.contains(.code), let shortcut = LineShortcut(head.plain) else { return nil }
    if block.type == .paragraph { return shortcut }
    guard case .turn(.todo, _) = shortcut else { return nil }
    return shortcut
  }

  private mutating func apply(_ shortcut: LineShortcut, to id: BlockID, after caret: Int) -> EditorSelection? {
    let divider = Block(id: newID(), .divider)
    return perform { tree in
      guard let text = tree[id]?.text, let position = tree.position(of: id) else { return nil }
      tree.setText(text.replacing(0..<caret, with: .empty), at: .text(id))
      switch shortcut {
      case .turn(let type, let isChecked):
        tree.turn(id, into: type)
        if type == .todo { tree.update(id) { $0.isChecked = isChecked } }
      case .code(let language):
        tree.turn(id, into: .code)
        tree.update(id) { $0.attributes.language = language.isEmpty ? nil : language }
      case .divider: tree.insert([BlockBranch(divider)], at: position)
      }
      return .caret(id, 0)
    }
  }
}
