import GRDB
import ShadowStore

/// The blocks that show a page or a database inside a page's body: a page link or a database view. The first one in the body of the page's own parent is its
/// place there, so it goes along when the page moves; any other is a link the owner added and stays.
enum PageLinks {
  static func block(showing page: PageID, variant: StoredChoice<PageVariant>, view: ViewID? = nil, id: BlockID) -> Block {
    var attributes = BlockAttributes()
    attributes.page = page
    attributes.view = view
    return Block(id: id, variant == .database ? .databaseView : .pageLink, attributes: attributes)
  }

  static func shows(_ block: Block, _ page: PageID) -> Bool { block.attributes.page == page && (block.type == .pageLink || block.type == .databaseView) }

  /// The position, or the end of the page when the block it was to go into is gone or holds no others.
  static func open(_ position: BlockPosition, in tree: BlockTree) -> BlockPosition {
    guard let parent = position.parent, !(tree[parent]?.type.known?.acceptsChildren ?? false) else { return position }
    return BlockPosition(index: tree.roots.count)
  }

  static func append(_ block: Block, to tree: inout BlockTree) { tree.insert([BlockBranch(block)], at: BlockPosition(index: tree.roots.count)) }
}

extension IndexReads {
  /// The first block showing each of the pages in one page's body.
  func pageLinks(to pages: some Sequence<PageID>, on parent: PageID) throws(FolioError) -> [PageID: Block] {
    let pages = Set(pages)
    let isLinked = try run { database in
      try Bool.fetchOne(
        database, sql: "SELECT EXISTS (SELECT 1 FROM \(LinkTable.name) WHERE target IN (SELECT value FROM json_each(?)) AND page = ? AND kind = ?)",
        arguments: [KeyList.text(pages), parent.text, LinkKind.embed.rawValue])
    }
    guard isLinked ?? false else { return [:] }
    let tree = try blocks(of: parent)
    var links = [PageID: Block]()
    for block in tree.ordered.compactMap({ tree[$0] }) {
      if let page = block.attributes.page, links[page] == nil, pages.contains(page), PageLinks.shows(block, page) { links[page] = block }
    }
    return links
  }
}
