nonisolated enum CodeLines {
  /// The widest line of code in a font of one width, where a tab and an ideograph take more room than a letter.
  static func longest(of code: String) -> String {
    let lines = code.split(omittingEmptySubsequences: true) { $0.isNewline }
    let widest = lines.max { width(of: $0) < width(of: $1) } ?? ""
    return String(widest).replacing("\t", with: "    ")
  }

  private static func width(of line: Substring) -> Int { line.unicodeScalars.reduce(0) { $0 + ($1 == "\t" ? 4 : $1.value > 0x10FF ? 2 : 1) } }
}
