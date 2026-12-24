/// Places in a formula as the engine counts them, in UTF-16.
nonisolated enum FormulaPlace {
  /// Nil for a place that is not in the text, or in the middle of a character.
  static func indices(_ range: Range<Int>, in text: String) -> Range<String.Index>? {
    let units = text.utf16
    guard range.lowerBound >= 0, range.upperBound <= units.count else { return nil }
    let lower = units.index(units.startIndex, offsetBy: range.lowerBound)
    let upper = units.index(units.startIndex, offsetBy: range.upperBound)
    guard let start = lower.samePosition(in: text), let end = upper.samePosition(in: text) else { return nil }
    return start..<end
  }
}
