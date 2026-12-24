import Foundation
import ShadowCore

extension BlockBranch {
  private static let id = BlockID(derivedID("\(FolioCore.identifier).comparable.block", ""))

  /// The branch without what reading its file again gives it anew: ids, and the words of a link to a page, which are always the page's title. `columns` are the names the
  /// columns of the table around it go by.
  func comparable(columns: [String: String] = [:]) -> BlockBranch {
    func comparable(_ text: RichText) -> RichText { RichText(text.spans.map { $0.style.isMention ? InlineSpan("page", $0.style) : $0 }) }
    var block = block.copy(id: Self.id)
    block.text = comparable(block.text)
    var columns = columns
    if !block.attributes.isEmpty {
      if !block.attributes.caption.isEmpty { block.attributes.caption = comparable(block.attributes.caption) }
      if block.type == .table {
        columns = Dictionary(block.attributes.tableColumns.enumerated().map { ($1.id, "c\($0)") }) { first, _ in first }
        block.attributes.tableColumns = block.attributes.tableColumns.map { TableColumn(id: columns[$0.id] ?? $0.id, width: $0.width) }
      } else if block.type == .tableRow {
        block.attributes.cells = Dictionary(block.attributes.cells.map { (columns[$0] ?? $0, comparable($1)) }) { first, _ in first }
      }
    }
    return BlockBranch(block, children.map { $0.comparable(columns: columns) })
  }
}
