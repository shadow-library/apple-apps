import FolioCore

/// A conditional section of a template, wherever in its pages it stands.
nonisolated struct TemplateSection: Equatable, Sendable, Identifiable {
  let id: BlockID
  let page: PageID
  let condition: TemplateCondition?
  /// The condition is one only a newer version of the app knows, so it is shown and left alone.
  let isUnreadable: Bool
  /// The first words of what it holds.
  let excerpt: String
  /// How many sections it stands in.
  let depth: Int

  /// In reading order, those of the template's own page first.
  static func all(in content: TemplateContent) -> [TemplateSection] {
    ownPages(of: content).flatMap { page in sections(of: page) }
  }

  /// The template's page and what is inside it. Templates of a database in it have forms and sections of their own.
  private static func ownPages(of content: TemplateContent) -> [PageContent] {
    let children = Dictionary(grouping: content.bundle.pages.values.filter { $0.page.place.container.parent != nil }) { $0.page.place.container.parent }
    var found = [content.template.root]
    var seen = Set(found)
    var index = 0
    while index < found.count {
      for page in (children[found[index]] ?? []).map(\.page.id).sorted() where seen.insert(page).inserted { found.append(page) }
      index += 1
    }
    return found.compactMap { content.bundle.pages[$0] }
  }

  private static func sections(of page: PageContent) -> [TemplateSection] {
    let tree = page.blocks
    return tree.ordered.compactMap { id in
      guard let block = tree[id], block.type == .conditional else { return nil }
      let condition = block.attributes.condition
      return TemplateSection(
        id: id, page: page.page.id, condition: condition, isUnreadable: condition == nil && block.attributes.members["condition"] != nil,
        excerpt: excerpt(of: id, in: tree), depth: tree.ancestors(of: id).count { tree[$0]?.type.known == .conditional })
    }
  }

  private static func excerpt(of section: BlockID, in tree: BlockTree) -> String {
    let words = tree.subtree(of: section).lazy.filter { $0 != section }.compactMap { tree[$0]?.text }.filter { !$0.isBlank }
    return words.prefix(3).map { VariableText.readable($0.plain) }.joined(separator: " · ")
  }
}
