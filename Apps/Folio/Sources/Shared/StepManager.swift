import Foundation

/// What the steps of a page need of the undo manager of its window. Tests put one in its place whose order they can see.
@MainActor
protocol StepManager: AnyObject {
  var canUndo: Bool { get }
  var canRedo: Bool { get }
  var undoActionName: String { get }
  var redoActionName: String { get }
  func undo()
  func redo()
  func removeAllActions(withTarget target: Any)
  /// Adds what takes a step back, to be undone by itself even when more is done at the same moment. The target only names the step, for taking it away again.
  func register(_ name: String, for target: AnyObject, _ takeBack: @escaping @MainActor () -> Void)
}

extension StepManager {
  func offers(_ name: String, isUndo: Bool) -> Bool { isUndo ? canUndo && undoActionName == name : canRedo && redoActionName == name }
}

extension UndoManager: StepManager {
  func register(_ name: String, for target: AnyObject, _ takeBack: @escaping @MainActor () -> Void) {
    // It makes one step of everything registered during one event, such as a sign that is typed and the shortcut it completes. A step made while the words of a field
    // hold the event's group open joins them, since a group within it would not be undone by itself either.
    let isAlone = groupingLevel == 0 && !isUndoing && !isRedoing
    let groups = groupsByEvent
    if isAlone {
      groupsByEvent = false
      beginUndoGrouping()
    }
    registerUndo(withTarget: target) { _ in takeBack() }
    if !name.isEmpty { setActionName(name) }
    if isAlone {
      endUndoGrouping()
      groupsByEvent = groups
    }
  }
}
