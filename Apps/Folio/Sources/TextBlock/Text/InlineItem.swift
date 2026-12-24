import FolioCore

/// A link or a mention in a text: what the caret is in or beside, and what opens on a click.
nonisolated struct InlineItem: Hashable {
  let target: InlineTarget
  /// All of it, in the text's own offsets.
  let range: Range<Int>
  let words: String

  /// The item a caret is in or beside, or that a range is all or part of. A mention beside the caret counts only when nothing lies between them.
  static func at(_ range: Range<Int>, in text: RichText) -> InlineItem? {
    if let mention = mentions(in: text).first(where: { range.isEmpty ? $0.range.lowerBound == range.lowerBound || $0.range.upperBound == range.lowerBound : $0.range == range }) {
      return mention
    }
    guard let link = text.link(at: range), range.isEmpty || (link.range.lowerBound <= range.lowerBound && range.upperBound <= link.range.upperBound) else { return nil }
    return InlineItem(target: .url(link.url), range: link.range, words: text.slice(link.range).plain)
  }

  /// The item that the character at an offset belongs to.
  static func covering(_ offset: Int, in text: RichText) -> InlineItem? { all(in: text).first { $0.range.contains(offset) } }

  static func all(in text: RichText) -> [InlineItem] {
    var (items, start) = ([InlineItem](), 0)
    for span in text.spans {
      let range = start..<start + span.text.utf16.count
      start = range.upperBound
      guard let target = span.style.target else { continue }
      if !span.style.isMention, let last = items.last, last.target == target, last.range.upperBound == range.lowerBound {
        items[items.count - 1] = InlineItem(target: target, range: last.range.lowerBound..<range.upperBound, words: last.words + span.text)
      } else {
        items.append(InlineItem(target: target, range: range, words: span.text))
      }
    }
    return items
  }

  private static func mentions(in text: RichText) -> [InlineItem] {
    all(in: text).filter { if case .url = $0.target { false } else { true } }
  }
}
