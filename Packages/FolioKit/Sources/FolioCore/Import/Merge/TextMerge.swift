import Foundation

/// A text of the app beside what a file said of it. Where the file still says it, the text keeps what the file has no word for: colors, dates, links to pages elsewhere.
struct TextMerge {
  private enum Token: Hashable {
    case unit(UInt16)
    case page(PageID)
  }

  /// A stretch of the text and the one that stands for it in the file. Words are the same on both sides; a mention can be any words.
  private struct Piece {
    var own: Range<Int>
    var told: Range<Int>
    var isWords: Bool
  }

  /// The text as the file has it, without what no line of it shows: the space around its lines.
  private var own: RichText
  private let whole: RichText
  private let told: RichText
  private var pieces = [Piece]()

  /// Nil when the file said something else. `isKnown` tells whether a page can be shown; one that cannot stands as the words the file has for it.
  init?(_ original: RichText, told: RichText, isKnown: (PageID) -> Bool) {
    guard let (own, ends) = Self.found(original, in: told, isKnown) else { return nil }
    self.told = told
    var spans = [InlineSpan]()
    var (start, before) = (0, 0)
    for (span, end) in zip(own.spans, ends) {
      var span = span
      if let page = span.style.target?.page, !isKnown(page) {
        span.text = told.slice(before..<end).plain
        span.style.target = nil
      }
      let length = span.text.utf16.count
      pieces.append(Piece(own: start..<(start + length), told: before..<end, isWords: !span.style.isMention))
      spans.append(span)
      (start, before) = (start + length, end)
    }
    self.own = RichText(spans)
    whole = original.targets.allSatisfy { $0.page.map(isKnown) ?? true } ? original : self.own
  }

  static func isSame(_ own: RichText, _ told: RichText, isKnown: (PageID) -> Bool) -> Bool { found(own, in: told, isKnown) != nil }

  private static func found(_ own: RichText, in told: RichText, _ isKnown: (PageID) -> Bool) -> (own: RichText, ends: [Int])? {
    if let ends = match(own, told, isKnown) { return (own, ends) }
    let own = own.withoutOuterSpaces
    return match(own, told, isKnown).map { (own, $0) }
  }

  /// The text with what the file says now. New words among others of one color get that color too.
  func merged(_ now: RichText) -> RichText {
    guard now != told else { return whole }
    let (told, new) = (Self.units(of: self.told), Self.units(of: now))
    var head = 0
    while head < min(told.count, new.count), told[head] == new[head] { head += 1 }
    var tail = 0
    while tail < min(told.count, new.count) - head, told[told.count - 1 - tail] == new[new.count - 1 - tail] { tail += 1 }
    var lower = told[..<head].reduce(0) { $0 + $1.length }
    var upper = self.told.length - told[(told.count - tail)...].reduce(0) { $0 + $1.length }
    for piece in pieces where !piece.isWords {
      if piece.told.lowerBound < lower, lower < piece.told.upperBound { lower = piece.told.lowerBound }
      if piece.told.lowerBound < upper, upper < piece.told.upperBound { upper = piece.told.upperBound }
    }
    let (start, end) = (place(of: lower, isEnd: true), place(of: upper, isEnd: false))
    let (before, after) = (own.slice(0..<start), own.slice(end..<max(end, own.length)))
    var middle = now.slice(lower..<max(lower, now.length - (self.told.length - upper)))
    let looks = Looks(before, after, was: self.told.slice(0..<lower), self.told.slice(upper..<self.told.length))
    if !middle.isEmpty { middle = middle.restyled(0..<middle.length, looks.apply) }
    let result = before + middle + after
    // Whatever went wrong, the words of the file are not to be lost.
    return Self.match(result, now, { _ in true }) == nil ? now : result
  }

  private func place(of offset: Int, isEnd: Bool) -> Int {
    for piece in pieces where isEnd ? piece.told.contains(offset - 1) : piece.told.contains(offset) {
      return piece.isWords ? piece.own.lowerBound + offset - piece.told.lowerBound : isEnd ? piece.own.upperBound : piece.own.lowerBound
    }
    return isEnd ? 0 : own.length
  }

  /// What the text on both sides of new words has in common that the file does not say. A highlight stands in the file, but not its color.
  private struct Looks {
    private var color: FolioColor?
    private var highlight: FolioColor?
    private var written: FolioColor?

    init(_ before: RichText, _ after: RichText, was told: RichText, _ rest: RichText) {
      guard let left = (before.spans.last ?? after.spans.first)?.style, let right = (after.spans.first ?? before.spans.last)?.style else { return }
      if left.color == right.color { color = left.color }
      guard left.highlight == right.highlight else { return }
      highlight = left.highlight
      written = (told.spans.last ?? rest.spans.first)?.style.highlight
    }

    func apply(_ style: inout InlineStyle) {
      if style.color == nil { style.color = color }
      if style.highlight == written, highlight != nil { style.highlight = highlight }
    }
  }

  // One character, or a mention, with its style.

  private struct Unit: Equatable {
    let text: String
    let style: InlineStyle

    var length: Int { text.utf16.count }

    /// The words of a link to a page are its title, whatever stands there.
    static func == (lhs: Unit, rhs: Unit) -> Bool { lhs.style == rhs.style && (lhs.text == rhs.text || lhs.style.target?.page != nil) }
  }

  private static func units(of text: RichText) -> [Unit] {
    text.spans.flatMap { span in span.style.isMention ? [Unit(text: span.text, style: span.style)] : span.text.map { Unit(text: String($0), style: span.style) } }
  }

  // Finding the text in what the file said.

  /// Where each span ends in the other text. Dates and pages that are not there can be any words, so the parts between them are looked for one after another.
  private static func match(_ own: RichText, _ told: RichText, _ isKnown: (PageID) -> Bool) -> [Int]? {
    var tokens = [Token]()
    var ends = [Int]()
    for span in told.spans {
      if let page = span.style.target?.page {
        tokens.append(.page(page))
        ends.append((ends.last ?? 0) + span.text.utf16.count)
      } else {
        for unit in span.text.utf16 {
          tokens.append(.unit(unit))
          ends.append((ends.last ?? 0) + 1)
        }
      }
    }
    var parts = [[Token]]()
    var part = [Token]()
    /// The parts that begin after a mention that can be anything, by the span it is.
    var opens = [Int]()
    for (index, span) in own.spans.enumerated() {
      if isOpen(span, isKnown) {
        parts.append(part)
        opens.append(index)
        part = []
      } else {
        part += self.tokens(of: span)
      }
    }
    parts.append(part)
    var starts = [Int]()
    var position = 0
    for (index, part) in parts.enumerated() {
      let start: Int?
      if index == 0 {
        start = tokens.starts(with: part) ? 0 : nil
      } else if index == parts.count - 1 {
        start = tokens.count - part.count >= position && tokens.suffix(part.count).elementsEqual(part) ? tokens.count - part.count : nil
      } else {
        start = first(part, in: tokens, from: position)
      }
      guard let start else { return nil }
      starts.append(start)
      position = start + part.count
    }
    guard position == tokens.count else { return nil }
    var result = [Int]()
    var (next, turn) = (0, 0)
    for (index, span) in own.spans.enumerated() {
      if turn < opens.count, opens[turn] == index {
        turn += 1
        next = starts[turn]
      } else {
        next += self.tokens(of: span).count
      }
      result.append(next == 0 ? 0 : ends[next - 1])
    }
    return result
  }

  private static func isOpen(_ span: InlineSpan, _ isKnown: (PageID) -> Bool) -> Bool {
    switch span.style.target {
    case .date: true
    case .page(let page), .block(let page, _): !isKnown(page)
    case .url, nil: false
    }
  }

  private static func tokens(of span: InlineSpan) -> [Token] { span.style.target?.page.map { [.page($0)] } ?? span.text.utf16.map(Token.unit) }

  private static func first(_ part: [Token], in tokens: [Token], from start: Int) -> Int? {
    guard tokens.count >= part.count + start else { return nil }
    return (start...(tokens.count - part.count)).first { tokens[$0...].starts(with: part) }
  }
}

extension RichText {
  /// The text without the space at its ends and around its line breaks.
  var withoutOuterSpaces: RichText {
    let lines = lines()
    return RichText(lines.enumerated().flatMap { index, line in (index > 0 ? [InlineSpan("\n")] : []) + line.trimmed { $0 == " " || $0 == "\t" }.spans })
  }
}
