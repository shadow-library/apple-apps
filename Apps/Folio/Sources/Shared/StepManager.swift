import Foundation

/// What the steps of a page need of the undo manager of its window. Tests put one in its place whose order they can see.
@MainActor
protocol StepManager: AnyObject {
  var canUndo: Bool { get }
  var canRedo: Bool { get }
  var isUndoing: Bool { get }
  var isRedoing: Bool { get }
  func undo()
  func redo()
  /// Whether the step it would take next is the one of that target, with nothing else open on top of it.
  func offers(_ target: AnyObject, isUndo: Bool) -> Bool
  /// Adds what takes a step back, to be undone by itself even when more is done at the same moment. False when it had to join what somebody else is doing.
  @discardableResult
  func register(_ name: String, for target: AnyObject, _ takeBack: @escaping @MainActor () -> Void) -> Bool
}

extension UndoManager.UserInfoKey {
  /// Whose step it is, since names and counts can be the same for the words typed into a field.
  fileprivate static let target = UndoManager.UserInfoKey(rawValue: "com.shadow.apps.folio.step")
}

extension UndoManager: StepManager {
  func offers(_ target: AnyObject, isUndo: Bool) -> Bool {
    guard groupingLevel == 0, isUndo ? canUndo : canRedo else { return false }
    return (isUndo ? undoActionUserInfoValue(forKey: .target) : redoActionUserInfoValue(forKey: .target)) as AnyObject? === target
  }

  func register(_ name: String, for target: AnyObject, _ takeBack: @escaping @MainActor () -> Void) -> Bool {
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
    setActionUserInfoValue(target, forKey: .target)
    if isAlone {
      endUndoGrouping()
      groupsByEvent = groups
    }
    return isAlone || isUndoing || isRedoing
  }
}
