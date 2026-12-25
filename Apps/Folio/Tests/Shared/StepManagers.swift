import Foundation

@testable import Folio

/// What a page's steps are registered with in a test: nothing, the system's undo manager, or one in its place that shows what it holds.
@MainActor
enum StepManagers: String, CaseIterable {
  case none, open, system

  /// The system's only where it keeps what it is given, which the one tests get outside an Apple system does not.
  static let present = allCases.filter { kind in
    guard kind == .system else { return true }
    let manager = UndoManager()
    manager.register("", for: manager) {}
    return manager.canUndo
  }

  func make() -> (any StepManager)? {
    switch self {
    case .none: nil
    case .open: OpenUndoManager()
    case .system: UndoManager()
    }
  }
}

extension StepManager {
  /// What the Edit menu adds to Undo and Redo.
  var names: (undo: String?, redo: String?) {
    if let manager = self as? UndoManager { return (manager.undoActionName, manager.redoActionName) }
    return (self as? OpenUndoManager).map { ($0.held.done.last ?? "", $0.held.undone.last ?? "") } ?? (nil, nil)
  }
}

/// Keeps the rules of the system's manager: what is registered is to be undone next, or to be redone while something is undone, and something new forgets what was
/// undone. A redo for which nothing is registered leaves an empty step to undo, as CI has seen the system's do, but such an undo leaves none to redo.
@MainActor
final class OpenUndoManager: StepManager {
  private struct Group {
    var name: String
    var target: AnyObject
    var parts: [(target: AnyObject, takeBack: @MainActor () -> Void)]
  }

  private var done: [Group] = []
  private var undone: [Group] = []
  private(set) var isUndoing = false
  private(set) var isRedoing = false
  private var isGroupMade = false
  /// While a field that was typed into just now holds its group open, which takes in whatever else is registered.
  var isHeldOpen = false

  /// The names of what can be undone and redone, the next one last.
  var held: (done: [String], undone: [String]) { (done.map(\.name), undone.map(\.name)) }

  var canUndo: Bool { !done.isEmpty }
  var canRedo: Bool { !undone.isEmpty }

  func offers(_ target: AnyObject, isUndo: Bool) -> Bool { !isHeldOpen && (isUndo ? done : undone).last?.target === target }

  func undo() {
    guard let group = done.popLast() else { return }
    (isUndoing, isGroupMade) = (true, false)
    for part in group.parts.reversed() { part.takeBack() }
    isUndoing = false
  }

  func redo() {
    guard let group = undone.popLast() else { return }
    (isRedoing, isGroupMade) = (true, false)
    for part in group.parts.reversed() { part.takeBack() }
    if !isGroupMade { done.append(Group(name: "Empty", target: self, parts: [])) }
    isRedoing = false
  }

  @discardableResult
  func register(_ name: String, for target: AnyObject, _ takeBack: @escaping @MainActor () -> Void) -> Bool {
    let isBusy = isUndoing || isRedoing
    var side = isUndoing ? undone : done
    if isBusy ? isGroupMade : isHeldOpen, var group = side.popLast() {
      if !name.isEmpty { group.name = name }
      group.target = target
      group.parts.append((target, takeBack))
      side.append(group)
    } else {
      side.append(Group(name: name, target: target, parts: [(target, takeBack)]))
    }
    if isUndoing { undone = side } else { done = side }
    if isBusy { isGroupMade = true } else { undone = [] }
    return isBusy || !isHeldOpen
  }

  /// As a field does with the words typed into it once it is left.
  func removeAllActions(withTarget target: AnyObject) {
    func rest(of groups: [Group]) -> [Group] {
      groups.compactMap { group in
        var group = group
        group.parts.removeAll { $0.target === target }
        return group.parts.isEmpty ? nil : group
      }
    }
    (done, undone) = (rest(of: done), rest(of: undone))
  }
}
