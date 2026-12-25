import FolioCore

/// What the format bars show of a selection: the marks all of it has, and a color only when it is the same everywhere.
nonisolated struct SelectionStyle: Hashable {
  var marks: TextMarks = []
  var color: FolioColor?
  var highlight: FolioColor?
  var isLink = false
  /// Whether any of it has a mark or a color.
  var isFormatted = false

  init(_ text: RichText, _ range: Range<Int>, typing: InlineStyle) {
    let styles = range.isEmpty ? [typing] : text.slice(range).spans.map(\.style)
    guard let first = styles.first else { return }
    marks = styles.dropFirst().reduce(first.marks) { $0.intersection($1.marks) }
    color = styles.allSatisfy { $0.color == first.color } ? first.color : nil
    highlight = styles.allSatisfy { $0.highlight == first.highlight } ? first.highlight : nil
    isLink = text.link(at: range) != nil
    isFormatted = styles.contains(where: \.isFormatted)
  }
}

nonisolated extension InlineStyle {
  /// This style after one change, as at a caret whose next letter takes it.
  func changed(_ change: InlineStyleChange) -> InlineStyle {
    var style = self
    switch change {
    case .clear: style = unformatted
    case .toggle(let mark): style.marks.formSymmetricDifference(mark)
    case .color(let color): style.color = color
    case .highlight(let color): style.highlight = color
    case .link(let target): style.target = target
    }
    return style
  }
}
