import FolioCore
import Foundation
import ShadowCore

/// Blocks for tests, named by their words.
enum BlockSketch {
  static func block(_ type: BlockType, _ words: String = "", _ children: [BlockBranch] = []) -> BlockBranch { BlockBranch(Block(type, RichText(words)), children) }

  static func editor(_ branches: [BlockBranch], page: PageID = PageID(UUID.v7())) -> EditorState { EditorState(BlockTree(page, branches)) }

  static func table(rows: Int, columns: Int) -> BlockBranch {
    var table = Block(.table)
    table.attributes.tableColumns = (0..<columns).map { TableColumn(id: "c\($0)") }
    return BlockBranch(table, (0..<rows).map { _ in BlockBranch(Block(.tableRow)) })
  }

  static func row(_ columns: [[BlockBranch]]) -> BlockBranch { BlockBranch(Block(.columns), columns.map { BlockBranch(Block(.column), $0) }) }
}

extension EditorState {
  /// The words of every block shown, set in by how deep each is.
  var outline: [String] {
    tree.rows(folded: folded).map { String(repeating: "  ", count: $0.depth) + (tree[$0.id].map { $0.text.isEmpty ? $0.type.rawValue : $0.text.plain } ?? "") }
  }
}
