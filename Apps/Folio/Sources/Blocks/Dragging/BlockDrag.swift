import FolioCore
import Foundation
import Observation

/// Blocks being dragged by the owner. Between this app's windows they move; the pasteboard only carries which drag it is, and the content for everyone else.
@MainActor
struct BlockDrag: Identifiable {
  let id = UUID()
  let model: PageEditorModel
  /// The outermost of the dragged blocks, in reading order.
  let ids: [BlockID]
  /// The handle it started at. The page can scroll it away meanwhile, and it is the one who learns that the drag is over.
  let handle: AnyObject?
}

@MainActor
@Observable
final class BlockDrags {
  /// A drag can end in any window of the app, so there is one place that knows of it.
  static let shared = BlockDrags()
  /// Marks a drag of this app on the pasteboard, so that text views, which know it nowhere, leave it to the page.
  static let marker = "com.shadow.apps.folio.block-drag"

  private(set) var current: BlockDrag?

  func begin(_ ids: [BlockID], of model: PageEditorModel, from handle: AnyObject? = nil) -> BlockDrag {
    let drag = BlockDrag(model: model, ids: ids, handle: handle)
    current = drag
    return drag
  }

  func end(_ id: UUID?) {
    if id == nil || current?.id == id { current = nil }
  }

  /// The drag a pasteboard's marker names, as long as it goes on.
  func drag(_ marker: Data?) -> BlockDrag? {
    guard let current, let marker, String(data: marker, encoding: .utf8) == current.id.uuidString else { return nil }
    return current
  }
}

extension PageEditorModel {
  /// What a drag that starts at a block takes along: the selection the block is part of, else the block, which is selected then.
  func dragged(from id: BlockID, in view: UUID) -> [BlockID] {
    if case .blocks(let ids) = selection, ids.contains(id) || ids.contains(where: { editor.tree.isInside(id, $0) }) {
      activate(view)
    } else {
      select(.blocks([id]), in: view)
    }
    return editor.copy(selection.blockIDs).map(\.block.id)
  }

  /// Puts dragged blocks at a target. Within a page they move; from another page they are put here first and leave the other one once this page is saved, so that
  /// they are never in neither.
  @discardableResult
  func accept(_ drag: BlockDrag, copying: Bool, at target: DropTarget, in view: UUID) -> Bool {
    activate(view)
    let source = drag.model
    if source === self, !copying { return perform { $0.drop(drag.ids, on: target) } }
    let branches = source.editor.copy(drag.ids)
    guard !branches.isEmpty, perform({ $0.drop(branches, on: target) }) else { return false }
    guard source !== self, !copying, source.isEditable else { return true }
    Task {
      await flush()
      guard case .saved = saveState else { return }
      source.perform { $0.delete(drag.ids) }
    }
    return true
  }

  /// Blocks that come from elsewhere, after a while: their target can be gone by then.
  func drop(_ branches: [BlockBranch], at target: DropTarget) {
    guard !branches.isEmpty else { return }
    if editor.tree.contains(target.block), perform({ $0.drop(branches, on: target) }) { return }
    perform { $0.insert(branches, at: BlockPosition(index: $0.tree.roots.count)) }
  }
}
