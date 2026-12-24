import Foundation

/// The undo a text view hands to the system: that of the page, so that the Edit menu, a shake and the three-finger gestures take back whole steps and not the letters
/// of one block. The text view's own changes are not registered at all.
nonisolated final class PageUndoManager: UndoManager {
  @MainActor
  final class Page {
    var undo: BlockTextUndo?

    nonisolated init() {}
  }

  let page = Page()

  override var canUndo: Bool {
    let page = page
    return MainActor.assumeIsolated { page.undo?.canUndo() ?? false }
  }

  override var canRedo: Bool {
    let page = page
    return MainActor.assumeIsolated { page.undo?.canRedo() ?? false }
  }

  override func undo() {
    let page = page
    MainActor.assumeIsolated { page.undo?.undo() }
  }

  override func redo() {
    let page = page
    MainActor.assumeIsolated { page.undo?.redo() }
  }

  override func undoNestedGroup() { undo() }

  @MainActor
  static func make() -> PageUndoManager {
    let manager = PageUndoManager()
    manager.disableUndoRegistration()
    return manager
  }
}
