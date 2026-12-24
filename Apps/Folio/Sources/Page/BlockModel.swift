import FolioCore
import Foundation
import Observation

/// Where the page wants the caret, for the one view that asked.
nonisolated struct CaretRequest: Hashable {
  let place: TextPlace
  let focus: BlockTextFocus
  /// The page view the owner is working in; another window on the same page leaves its caret alone.
  let view: UUID?
}

/// One block on screen. A line observes only its own block, so typing redraws one line and not the page.
@MainActor
@Observable
final class BlockModel: Identifiable {
  let id: BlockID
  private(set) var block: Block
  /// Selected as a whole, not its text.
  private(set) var isSelected = false
  /// Asks for the caret in the block's text, its caption or, for a table row, one of its cells.
  private(set) var caret: CaretRequest?

  init(_ block: Block, isSelected: Bool) {
    id = block.id
    self.block = block
    self.isSelected = isSelected
  }

  func show(_ new: Block) { if new != block { block = new } }
  func setSelected(_ new: Bool) { if new != isSelected { isSelected = new } }
  func ask(_ request: CaretRequest?) { if request != caret { caret = request } }
}
