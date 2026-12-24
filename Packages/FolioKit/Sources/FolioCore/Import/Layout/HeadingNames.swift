import Foundation

/// The headings of a page by what a link has after `#` to lead to one: the form GitHub gives it, or its words.
struct HeadingNames {
  private var slugs: [String: BlockID] = [:]
  private var words: [String: BlockID] = [:]
  private var taken: [String: Int] = [:]

  /// The title stands in most files as their first heading, and leads to the page itself.
  init(title: String, _ branches: [BlockBranch]) {
    if !title.isEmpty { _ = next(title) }
    add(branches)
  }

  subscript(name: String) -> BlockID? {
    if let block = slugs[name] ?? slugs[name.lowercased()] { return block }
    // A way through several headings, as notes write it, ends at the last.
    return words[TextFolding.caseFolded(name.split(separator: "#").last.map(String.init) ?? name).trimmingCharacters(in: .whitespaces)]
  }

  private mutating func add(_ branches: [BlockBranch]) {
    for branch in branches {
      if branch.block.type.known?.isHeading ?? false, !branch.block.text.isBlank {
        let plain = branch.block.text.plain
        slugs[next(plain)] = branch.block.id
        let key = TextFolding.caseFolded(plain).trimmingCharacters(in: .whitespaces)
        if words[key] == nil { words[key] = branch.block.id }
      }
      add(branch.children)
    }
  }

  private mutating func next(_ heading: String) -> String {
    let base = Self.slug(heading)
    var slug = base
    var number = taken[base] ?? 0
    while taken[slug] != nil {
      number += 1
      slug = "\(base)-\(number)"
    }
    taken[base] = number
    if taken[slug] == nil { taken[slug] = 0 }
    return slug
  }

  /// Letters in lowercase, digits, dashes and underscores, with a dash for each space.
  private static func slug(_ heading: String) -> String {
    var slug = String.UnicodeScalarView()
    for scalar in heading.trimmingCharacters(in: .whitespacesAndNewlines).lowercased().unicodeScalars {
      if scalar.properties.isWhitespace {
        slug.append("-")
      } else if scalar == "-" || scalar == "_" || scalar.properties.isAlphabetic || scalar.properties.numericType == .decimal
        || scalar.properties.generalCategory == .nonspacingMark
      {
        slug.append(scalar)
      }
    }
    return String(slug)
  }
}
