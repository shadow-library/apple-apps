import GRDB
import ShadowCore

public enum LinkKind: String, CaseIterable, Hashable, Sendable {
  /// A mention or link inside text.
  case mention
  /// A page link block or an inline database.
  case embed
  /// A relation cell of a row.
  case relation
}

struct PageLink: Hashable, Sendable {
  let target: PageID
  let block: BlockID?
  let kind: LinkKind
}

/// Which page points to which, from text, blocks and relation cells: what backlinks are read from.
enum LinkTable {
  static let name = IndexTable.prefix + "link"

  static let definition = """
    CREATE TABLE \(name) (
      source TEXT NOT NULL, target TEXT NOT NULL, kind TEXT NOT NULL, target_block TEXT NOT NULL, page TEXT NOT NULL, PRIMARY KEY (source, target, kind, target_block)
    ) STRICT, WITHOUT ROWID;
    CREATE INDEX \(name)_target ON \(name) (target, page);
    """

  static func replace(_ links: Set<PageLink>, from source: String, on page: PageID?, in database: Database) throws {
    try database.execute(sql: "DELETE FROM \(name) WHERE source = ?", arguments: [source])
    guard let page else { return }
    for link in links {
      try database.execute(
        sql: "INSERT INTO \(name) (source, target, kind, target_block, page) VALUES (?, ?, ?, ?, ?)",
        arguments: [source, link.target.text, link.kind.rawValue, link.block?.text ?? "", page.text])
    }
  }

  static func links(of text: RichText) -> Set<PageLink> {
    Set(
      text.targets.compactMap { target in
        switch target {
        case .page(let page): PageLink(target: page, block: nil, kind: .mention)
        case .block(let page, let block): PageLink(target: page, block: block, kind: .mention)
        case .url, .date: nil
        }
      })
  }

  static func links(of block: BlockRecord) -> Set<PageLink> {
    var links = links(of: block.text?.text ?? .empty).union(Self.links(of: block.attributes.caption))
    for cell in block.attributes.cells.values { links.formUnion(Self.links(of: cell)) }
    if let page = block.attributes.page, block.type == .pageLink || block.type == .databaseView { links.insert(PageLink(target: page, block: nil, kind: .embed)) }
    return links
  }

  static func links(of cell: CellRecord) -> Set<PageLink> {
    switch cell.value {
    case .relation(let pages): Set(pages.map { PageLink(target: $0, block: nil, kind: .relation) })
    case .text(let text): links(of: text)
    default: []
    }
  }
}
