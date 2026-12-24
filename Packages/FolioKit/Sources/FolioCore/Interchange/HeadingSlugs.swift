import Foundation

/// What a link has after `#` to lead to a heading, made as GitHub and most programs that show Markdown make it. An import has to count as the export did.
struct HeadingSlugs {
  private var taken: [String: Int] = [:]

  /// The title stands in a file as its first heading.
  init(title: String = "") {
    if !title.isEmpty { _ = next(title) }
  }

  mutating func next(_ heading: String) -> String {
    let base = Self.slug(heading)
    var slug = base
    var number = taken[base] ?? 0
    while taken[slug] != nil {
      number += 1
      slug = base + "-\(number)"
    }
    taken[base] = number
    taken[slug] = taken[slug] ?? 0
    return slug
  }

  private static func slug(_ heading: String) -> String {
    var slug = String.UnicodeScalarView()
    for scalar in heading.trimmingCharacters(in: .whitespacesAndNewlines).lowercased().unicodeScalars {
      switch scalar.properties.generalCategory {
      case .uppercaseLetter, .lowercaseLetter, .titlecaseLetter, .modifierLetter, .otherLetter, .nonspacingMark, .spacingMark, .enclosingMark, .decimalNumber, .letterNumber,
        .connectorPunctuation:
        slug.append(scalar)
      default: if scalar == "-" { slug.append(scalar) } else if scalar.properties.isWhitespace { slug.append("-") }
      }
    }
    return String(slug)
  }
}
