import FolioCore
import ShadowStore

/// Changes to blocks that a template's panels make beside the open editor. Save what the editor holds first.
nonisolated struct TemplateBlocks: Sendable {
  private let workspace: FolioWorkspace

  init(_ workspace: FolioWorkspace) {
    self.workspace = workspace
  }

  func setCondition(_ condition: TemplateCondition?, of section: BlockID, on page: PageID) async throws(FolioError) {
    try await edit(page) { tree in tree.update(section) { $0.attributes.condition = condition } }
  }

  /// Adds a section with an empty line to write in, at the end of the page.
  func addSection(_ condition: TemplateCondition?, to page: PageID) async throws(FolioError) -> BlockID {
    var attributes = BlockAttributes()
    attributes.condition = condition
    let section = Block(.conditional, attributes: attributes)
    let branch = BlockBranch(section, [BlockBranch(Block())])
    try await edit(page) { tree in tree.insert([branch], at: BlockPosition(index: tree.roots.count)) }
    return section.id
  }

  func remove(_ blocks: [BlockID], from page: PageID) async throws(FolioError) {
    try await edit(page) { tree in for block in blocks { tree.remove(block) } }
  }

  private func edit(_ page: PageID, _ change: @escaping @Sendable (inout BlockTree) -> Void) async throws(FolioError) {
    try await workspace.write { moment, transaction in
      let base = try IndexReads(transaction).blocks(of: page)
      var edited = base
      change(&edited)
      _ = try BlockWrites.commit(edited, from: base, at: moment, in: &transaction)
    }
  }
}
