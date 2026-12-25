import FolioCore
import Foundation

/// Carries out what the keys mean while blocks are selected.
extension BlockContext {
  /// False leaves the key to the window.
  func press(_ press: BlockKeyPress) -> Bool {
    let ids = model.selection.blockIDs
    guard let action = BlockKeys.action(for: press, in: model.editor, cursor: surface.cursor, page: max(surface.shown.count - 1, 1)) else { return false }
    model.activate(view)
    switch action {
    case .select(let selection):
      if selection == .none { surface.isSelecting = false }
      let line: BlockTextFocus.Place? = press.key == .up ? .lastLine(x: 0) : press.key == .down ? .firstLine(x: 0) : nil
      model.select(selection, in: view, at: line)
      surface.cursor = selection.blockIDs.first.map { BlockCursor(anchor: $0, lead: $0) }
    case .extend(let from, let to):
      model.selectBlocks(from: from, to: to)
      surface.cursor = BlockCursor(anchor: from, lead: to)
    case .fold(let id, let isFolded): model.setFolded(isFolded, id)
    case .open(let id): surface.open(id, in: model, view: view)
    case .delete: model.perform { $0.delete(ids) }
    case .indent: model.perform { $0.indent(ids) }
    case .outdent: model.perform { $0.outdent(ids) }
    }
    return true
  }

  func copySelection() { surface.copy(model.selection.blockIDs, of: model) }
  func cutSelection() { surface.cut(model.selection.blockIDs, of: model) }
  func pasteAtSelection() { surface.paste(into: model, view: view) }
  func deleteSelection() { _ = press(BlockKeyPress(key: .delete)) }

  func selectEverything() {
    model.activate(view)
    model.selectAll()
    surface.cursor = nil
  }
}

/// The page's undo for the system while no text has the caret: the Edit menu, a shake, the three-finger gestures.
nonisolated final class BlockUndoManager: UndoManager {
  @MainActor
  final class Page {
    weak var model: PageEditorModel?

    nonisolated init() {}
  }

  let page = Page()

  override var canUndo: Bool {
    let page = page
    return MainActor.assumeIsolated { page.model?.canUndo ?? false }
  }

  override var canRedo: Bool {
    let page = page
    return MainActor.assumeIsolated { page.model?.canRedo ?? false }
  }

  override func undo() {
    let page = page
    MainActor.assumeIsolated { _ = page.model?.undo() }
  }

  override func redo() {
    let page = page
    MainActor.assumeIsolated { _ = page.model?.redo() }
  }

  override func undoNestedGroup() { undo() }

  @MainActor
  static func make() -> BlockUndoManager {
    let manager = BlockUndoManager()
    manager.disableUndoRegistration()
    return manager
  }
}
