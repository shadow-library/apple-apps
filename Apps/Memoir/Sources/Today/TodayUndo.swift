import Foundation
import ShadowDesignSystem

@MainActor
enum TodayUndo {
  static func sync(_ toasts: ShadowToastCenter, with undoManager: UndoManager?) {
    clear(toasts, in: undoManager)
    guard let undo = toasts.current?.action, undo.identifier == TodayAccessibilityID.toastUndo else { return }
    undoManager?.registerUndo(withTarget: toasts) { _ in MainActor.assumeIsolated { undo.perform() } }
    undoManager?.setActionName(String(localized: "Quest Change", table: "Today"))
  }

  static func clear(_ toasts: ShadowToastCenter, in undoManager: UndoManager?) {
    undoManager?.removeAllActions(withTarget: toasts)
  }
}
