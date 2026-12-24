import Foundation

/// What the properties of a database are called at the top of its rows' files, where a name may stand only once, whatever its case, and none that every page has.
enum FrontMatterNames {
  private static let own: Set<String> = ["title", "icon", "tags", "created", "edited", "summary"]

  /// One for each property, in their order.
  static func names(of properties: [String]) -> [String] {
    var taken = own
    return properties.map { property in
      let name = property.split(whereSeparator: \.isNewline).joined(separator: " ").withoutControls
      var key = name
      var number = 1
      while key.allSatisfy(\.isWhitespace) || !taken.insert(key.lowercased()).inserted {
        number += 1
        key = name + " \(number)"
      }
      return key
    }
  }
}

extension String {
  /// A text without the characters that no line shows and that front matter must not have, or other programs refuse all of it.
  var withoutControls: String {
    guard utf8.contains(where: { $0 < 0x20 || $0 == 0x7F || $0 == 0xC2 }) else { return self }
    return String(String.UnicodeScalarView(withPlainBreaks.unicodeScalars.filter { $0.properties.generalCategory != .control || $0 == "\n" || $0 == "\t" }))
  }
}
