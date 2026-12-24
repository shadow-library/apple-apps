/// Characters before the caret that open a menu, with what was typed after them to search it.
public struct TypingTrigger: Hashable, Sendable {
  public enum Kind: String, CaseIterable, Hashable, Sendable {
    /// `/` for blocks, only in a block's own text.
    case command
    /// `@` for pages, blocks and dates.
    case mention
    /// `[[` for pages.
    case pageLink
  }

  public let kind: Kind
  public let query: String
  /// From the first of the characters to the caret.
  public let range: Range<Int>

  static let longestQuery = 60

  /// The trigger nearest to the caret in one line of text. Characters inside a word, code, a link or a mention are none, and a query that is too long, starts with a
  /// space or has two in a row ends one.
  public static func before(_ caret: Int, in text: RichText, _ kinds: Set<Kind> = Set(Kind.allCases)) -> TypingTrigger? {
    var query = [Character]()
    var offset = caret
    var closesLink = false
    let spans = text.slice(0..<caret).spans
    guard var index = spans.indices.last else { return nil }
    var rest = Substring(spans[index].text)
    func isBoundary() -> Bool {
      let previous = rest.last ?? (index > 0 ? spans[index - 1].text.last : nil)
      return previous.map { $0.isWhitespace || "([{\"'\u{201C}\u{2018}\u{2014}\u{2013}".contains($0) } ?? true
    }
    while query.count <= longestQuery {
      while rest.isEmpty, index > 0 {
        index -= 1
        rest = Substring(spans[index].text)
      }
      let style = spans[index].style
      guard !style.marks.contains(.code), style.target == nil, let character = rest.popLast(), !character.isNewline else { return nil }
      offset -= String(character).utf16.count
      let kind: Kind? =
        switch character {
        case "/" where isBoundary(): .command
        case "@" where isBoundary(): .mention
        case "[" where !closesLink && (rest.last ?? (index > 0 ? spans[index - 1].text.last : nil)) == "[": .pageLink
        default: nil
        }
      if let kind, kinds.contains(kind), query.last?.isWhitespace != true {
        let typed = String(query.reversed())
        if !typed.contains("  ") { return TypingTrigger(kind: kind, query: typed, range: (kind == .pageLink ? offset - 1 : offset)..<caret) }
      }
      closesLink = closesLink || character == "]"
      query.append(character)
    }
    return nil
  }
}

extension EditorState {
  /// The menu to show at the caret, if any; nil after `dismissTrigger` until it is typed anew.
  public var trigger: TypingTrigger? {
    guard case .text(let current) = selection, current.isCaret, let found = trigger(at: current) else { return nil }
    if let dismissedTrigger, dismissedTrigger.place == current.place, dismissedTrigger.range.lowerBound == found.range.lowerBound { return nil }
    return found
  }

  /// Keeps the menu closed, as Escape does.
  public mutating func dismissTrigger() {
    guard case .text(let current) = selection, let trigger else { return }
    dismissedTrigger = TextSelection(current.place, trigger.range)
  }

  func trigger(at caret: TextSelection) -> TypingTrigger? {
    guard let type = tree.type(of: caret.place.block), type != .code, let text = tree.text(at: caret.place) else { return nil }
    if case .text = caret.place { return TypingTrigger.before(caret.range.lowerBound, in: text) }
    return TypingTrigger.before(caret.range.lowerBound, in: text, [.mention, .pageLink])
  }
}
