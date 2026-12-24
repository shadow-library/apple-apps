import Foundation

/// The headings of a page by what a link has after `#` to lead to one: the form GitHub gives it, or its words.
struct HeadingNames {
  private var slugs: [String: BlockID] = [:]
  private var words: [String: BlockID] = [:]
  private var next: HeadingSlugs

  /// The title stands in most files as their first heading, and leads to the page itself.
  init(title: String, _ branches: [BlockBranch]) {
    next = HeadingSlugs(title: title)
    add(branches)
  }

  subscript(name: String) -> BlockID? {
    if let block = slugs[name] ?? slugs[name.lowercased()] { return block }
    // A way through several headings, as notes write it, ends at the last.
    return words[TextFolding.caseFolded(name.split(separator: "#").last.map(String.init) ?? name).trimmingCharacters(in: .whitespaces)]
  }

  /// The same headings under the ids they have now.
  func mapped(_ ids: [BlockID: BlockID]) -> HeadingNames {
    var names = self
    names.slugs = slugs.mapValues { ids[$0] ?? $0 }
    names.words = words.mapValues { ids[$0] ?? $0 }
    return names
  }

  private mutating func add(_ branches: [BlockBranch]) {
    for branch in branches {
      if branch.block.type.known?.isHeading ?? false, !branch.block.text.isBlank {
        let plain = branch.block.text.plain
        slugs[next.next(plain)] = branch.block.id
        let key = TextFolding.caseFolded(plain).trimmingCharacters(in: .whitespaces)
        if words[key] == nil { words[key] = branch.block.id }
      }
      add(branch.children)
    }
  }
}
