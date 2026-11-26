import Foundation

nonisolated enum SharedAccessibilityID {
  static func slug(_ raw: String) -> String {
    var result = ""
    var previous: Character?
    for character in raw {
      defer { previous = character }
      if character.isUppercase, previous?.isLowercase == true, result.last != "-" { result.append("-") }
      if character.isASCII, character.isLetter || character.isNumber {
        result.append(contentsOf: character.lowercased())
        continue
      }
      if result.last != "-", !result.isEmpty { result.append("-") }
    }
    while result.last == "-" { result.removeLast() }
    return result
  }
}
