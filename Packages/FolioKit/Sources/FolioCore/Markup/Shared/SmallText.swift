/// Raised and lowered text, which a span has no style for. `10²` says what `102` would not; what has no small form stays as it is.
enum SmallText {
  static func text(_ text: String, raised: Bool) -> String {
    let forms = raised ? raisedForms : loweredForms
    let small = text.compactMap { $0.isWhitespace ? $0 : forms[$0] }
    return small.count == text.count ? String(small) : text
  }

  private static let raisedForms = Dictionary(uniqueKeysWithValues: zip("0123456789+-−=()ni", "⁰¹²³⁴⁵⁶⁷⁸⁹⁺⁻⁻⁼⁽⁾ⁿⁱ"))
  private static let loweredForms = Dictionary(uniqueKeysWithValues: zip("0123456789+-−=()", "₀₁₂₃₄₅₆₇₈₉₊₋₋₌₍₎"))
}
