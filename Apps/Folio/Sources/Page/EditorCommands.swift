import FolioCore
import Foundation
import Observation

/// The state of the Format and Insert menus for one page view. It is set only when something in it changed, so that menus are not built anew with every keystroke.
@MainActor
@Observable
final class EditorCommands {
  private(set) var state = EditorCommandState()

  func refresh(from editor: PageEditorModel) {
    let new = EditorCommandState(editor.editor)
    if new != state { state = new }
  }

  func target(for editor: PageEditorModel, in view: UUID) -> EditorCommandTarget {
    EditorCommandTarget(
      isActive: { [self] in state.active.contains($0) }, canPerform: { [self] in state.possible.contains($0) },
      perform: { command in
        editor.activate(view)
        editor.run(command)
      })
  }
}
