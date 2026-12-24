import FolioCore

nonisolated extension BlockTextMatches {
  enum Mark: Hashable {
    case found, current
  }

  /// What to mark in a text of this length. The text can have become shorter since they were found.
  func marks(within length: Int) -> [(range: Range<Int>, mark: Mark)] {
    ranges.compactMap { range in range.isEmpty || range.lowerBound < 0 || range.upperBound > length ? nil : (range, range == current ? .current : .found) }
  }

  /// A text cut where marks begin and end, each piece with its mark. A mention stays whole and is marked when any of it is.
  func pieces(of text: RichText) -> [(span: InlineSpan, mark: Mark?)] {
    let marks = marks(within: text.length)
    var (pieces, start) = ([(span: InlineSpan, mark: Mark?)](), 0)
    for span in text.spans {
      let whole = start..<start + span.text.utf16.count
      start = whole.upperBound
      let inside = marks.filter { $0.range.overlaps(whole) }
      guard !inside.isEmpty, !span.style.isMention else {
        pieces.append((span, inside.first?.mark))
        continue
      }
      let cuts = Set(inside.flatMap { [$0.range.lowerBound, $0.range.upperBound] }.filter(whole.contains) + [whole.lowerBound, whole.upperBound]).sorted()
      for (lower, upper) in zip(cuts, cuts.dropFirst()) {
        pieces += text.slice(lower..<upper).spans.map { ($0, inside.first { $0.range.contains(lower) }?.mark) }
      }
    }
    return pieces
  }
}
