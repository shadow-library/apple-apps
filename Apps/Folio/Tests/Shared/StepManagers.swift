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

/// Keeps the rules of the system's manager: what is registered is to be undone next, or to be redone while something is undone, and something new forgets what was
/// undone.
@MainActor
final class OpenUndoManager: StepManager {
  private struct Action {
    let name: String
    let target: AnyObject
    let takeBack: @MainActor () -> Void
  }

  private var done: [Action] = []
  private var undone: [Action] = []
  private(set) var isUndoing = false
  private(set) var isRedoing = false

  /// The names of what can be undone and redone, the next one last.
  var names: (done: [String], undone: [String]) { (done.map(\.name), undone.map(\.name)) }

  var canUndo: Bool { !done.isEmpty }
  var canRedo: Bool { !undone.isEmpty }
  var undoActionName: String { done.last?.name ?? "" }
  var redoActionName: String { undone.last?.name ?? "" }

  func holds(_ count: Int, isUndo: Bool) -> Bool { (isUndo ? done : undone).count == count }

  func undo() {
    guard let action = done.popLast() else { return }
    isUndoing = true
    action.takeBack()
    isUndoing = false
  }

  func redo() {
    guard let action = undone.popLast() else { return }
    isRedoing = true
    action.takeBack()
    isRedoing = false
  }

  func register(_ name: String, for target: AnyObject, _ takeBack: @escaping @MainActor () -> Void) {
    let action = Action(name: name, target: target, takeBack: takeBack)
    if isUndoing { undone.append(action) } else { done.append(action) }
    if !isUndoing, !isRedoing { undone = [] }
  }

  /// As a field does with the words typed into it once it is left.
  func removeAllActions(withTarget target: AnyObject) {
    done.removeAll { $0.target === target }
    undone.removeAll { $0.target === target }
  }
}
