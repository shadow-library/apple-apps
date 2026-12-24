/// A stretch of a text that stayed, went or came.
public struct DiffPiece: Hashable, Sendable {
  public enum Change: Hashable, Sendable {
    case same
    case removed
    case added
  }

  public let change: Change
  /// What stayed looks as it does in the newer text.
  public let text: RichText

  public init(change: Change, text: RichText) {
    self.change = change
    self.text = text
  }
}

/// What changed between two texts, word by word. The pieces in order are both texts at once: those that stayed or came are the newer one, those that stayed or went
/// have the words of the older one.
public struct TextDiff: Hashable, Sendable {
  public let pieces: [DiffPiece]
  /// Whether words that stayed have other marks, colours or links now.
  public let isRestyled: Bool

  /// How many words may go and come before whole sentences are compared, and how many of those before the text counts as replaced.
  private static let limit = 1000

  public init(from old: RichText, to new: RichText) {
    guard old != new else {
      pieces = new.isEmpty ? [] : [DiffPiece(change: .same, text: new)]
      isRestyled = false
      return
    }
    let (before, after) = (TextToken.tokens(of: old), TextToken.tokens(of: new))
    var isRestyled = false
    var pieces = [DiffPiece]()
    for run in Self.runs(before, after) {
      let (went, came) = (TextToken.text(of: before[run.old]), TextToken.text(of: after[run.new]))
      if run.isSame {
        pieces.append(DiffPiece(change: .same, text: came))
        isRestyled = isRestyled || went != came
      } else {
        if !went.isEmpty { pieces.append(DiffPiece(change: .removed, text: went)) }
        if !came.isEmpty { pieces.append(DiffPiece(change: .added, text: came)) }
      }
    }
    self.pieces = pieces
    self.isRestyled = isRestyled
  }

  public var isSame: Bool { !isRestyled && pieces.allSatisfy { $0.change == .same } }
  public var addsOrRemoves: Bool { pieces.contains { $0.change != .same } }

  private static func runs(_ before: [TextToken], _ after: [TextToken]) -> [EditScript.Run] {
    var words = Numbering<TextToken.Key>()
    let (old, new) = (before.map { words($0.key) }, after.map { words($0.key) })
    if let runs = EditScript.runs(old, new, limit: limit) { return joined(runs, before) }
    let (oldParts, newParts) = (TextToken.sentences(before), TextToken.sentences(after))
    var sentences = Numbering<[Int]>()
    guard let runs = EditScript.runs(oldParts.map { sentences(Array(old[$0])) }, newParts.map { sentences(Array(new[$0])) }, limit: limit) else {
      return [EditScript.Run(old: 0..<before.count, new: 0..<after.count, isSame: false)]
    }
    func tokens(_ run: Range<Int>, of parts: [Range<Int>], _ count: Int) -> Range<Int> {
      let start = run.lowerBound < parts.count ? parts[run.lowerBound].lowerBound : count
      return start..<(run.isEmpty ? start : parts[run.upperBound - 1].upperBound)
    }
    return runs.map { EditScript.Run(old: tokens($0.old, of: oldParts, before.count), new: tokens($0.new, of: newParts, after.count), isSame: $0.isSame) }
  }

  /// Two words replaced side by side read as one change, not as two with the space between them kept.
  private static func joined(_ runs: [EditScript.Run], _ before: [TextToken]) -> [EditScript.Run] {
    func isReplacement(_ run: EditScript.Run) -> Bool { !run.isSame && !run.old.isEmpty && !run.new.isEmpty }
    var result = [EditScript.Run]()
    for run in runs {
      if isReplacement(run), let gap = result.last, gap.isSame, before[gap.old].allSatisfy(\.isBlank), let first = result.dropLast().last, isReplacement(first) {
        result.removeLast(2)
        result.append(EditScript.Run(old: first.old.lowerBound..<run.old.upperBound, new: first.new.lowerBound..<run.new.upperBound, isSame: false))
      } else {
        result.append(run)
      }
    }
    return result
  }
}

/// Gives equal things equal numbers, which compare quickly.
private struct Numbering<Key: Hashable> {
  private var numbers = [Key: Int]()

  mutating func callAsFunction(_ key: Key) -> Int {
    if let number = numbers[key] { return number }
    numbers[key] = numbers.count
    return numbers.count - 1
  }
}

/// A word, a mention, a stretch of spaces or any other single character, with the styles it is written in.
private struct TextToken {
  enum Key: Hashable {
    case text(String)
    case mention(String, InlineTarget)
  }

  var key: Key
  var spans: [InlineSpan]
  let isBlank: Bool

  static func text(of tokens: ArraySlice<TextToken>) -> RichText { RichText(tokens.flatMap(\.spans)) }

  static func tokens(of text: RichText) -> [TextToken] {
    var tokens = [TextToken]()
    var open: Kind?
    for span in text.spans {
      if span.style.isMention, let target = span.style.target {
        tokens.append(TextToken(key: .mention(span.text, target), spans: [span], isBlank: false))
        open = nil
        continue
      }
      for part in parts(of: span.text) {
        let piece = InlineSpan(part.text, span.style)
        if part.kind != .single, part.kind == open, case .text(let before) = tokens.last?.key {
          tokens[tokens.count - 1].key = .text(before + part.text)
          tokens[tokens.count - 1].spans.append(piece)
        } else {
          tokens.append(TextToken(key: .text(part.text), spans: [piece], isBlank: part.kind == .blank))
        }
        open = part.kind
      }
    }
    return tokens
  }

  /// The tokens up to and with each line break, or the space after a sentence's end.
  static func sentences(_ tokens: [TextToken]) -> [Range<Int>] {
    var sentences = [Range<Int>]()
    var start = 0
    for (index, token) in tokens.enumerated() {
      let ends: Bool =
        switch token.key {
        case .text("\n"), .text("\u{3002}"): true
        case .text: token.isBlank && index > 0 && [.text("."), .text("!"), .text("?")].contains(tokens[index - 1].key)
        case .mention: false
        }
      guard ends else { continue }
      sentences.append(start..<(index + 1))
      start = index + 1
    }
    if start < tokens.count { sentences.append(start..<tokens.count) }
    return sentences
  }

  private enum Kind {
    case word
    case blank
    case single
  }

  private static func parts(of text: String) -> [(text: String, kind: Kind)] {
    var parts = [(text: String, kind: Kind)]()
    var start = text.startIndex
    var current: Kind?
    for index in text.indices {
      let kind = kind(of: text[index])
      if let current, kind != current || kind == .single {
        parts.append((String(text[start..<index]), current))
        start = index
      }
      current = kind
    }
    if let current { parts.append((String(text[start...]), current)) }
    return parts
  }

  private static func kind(of character: Character) -> Kind {
    if character.isNewline { return .single }
    if character.isWhitespace { return .blank }
    guard character.isLetter || character.isNumber || character == "_", let scalar = character.unicodeScalars.first, !isWrittenWithoutSpaces(scalar) else { return .single }
    return .word
  }

  /// Chinese, Japanese, Thai and their like put no spaces between words, so each character is compared by itself.
  private static func isWrittenWithoutSpaces(_ scalar: Unicode.Scalar) -> Bool {
    scalar.properties.isIdeographic || (0x3040...0x30FF).contains(scalar.value) || (0x0E00...0x0EFF).contains(scalar.value) || (0x1000...0x109F).contains(scalar.value)
      || (0x1780...0x17FF).contains(scalar.value)
  }
}
