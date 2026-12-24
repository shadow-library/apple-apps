import FolioCore

/// Template text for places too small to show braces: each variable stands as the bare name it goes by.
nonisolated enum VariableText {
  static func readable(_ text: String) -> String {
    guard text.contains("{{") else { return text }
    var result = ""
    var rest = text[...]
    while let open = rest.firstRange(of: "{{") {
      let after = rest[open.upperBound...]
      guard let close = after.firstRange(of: "}}") else { break }
      result += rest[..<open.lowerBound]
      let body = after[..<close.lowerBound]
      let name = body.prefix { $0 != "|" && $0 != ":" }.split(separator: " ").joined(separator: " ")
      result += name.isEmpty ? "{{\(body)}}" : name.replacing("_", with: " ")
      rest = after[close.upperBound...]
    }
    return result + rest
  }

  static func variable(_ key: String) -> String { "{{\(key)}}" }

  /// A question's name as words, for a sample answer that explains itself.
  static func words(_ key: String) -> String {
    let words = key.replacing("_", with: " ")
    return words.prefix(1).uppercased() + words.dropFirst()
  }
}
