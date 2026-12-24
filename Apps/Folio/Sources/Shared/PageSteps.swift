import FolioCore
import Foundation
import Observation

/// What the Undo command can take back on the page in a window, apart from the words of its text, which have a history of their own: the title, the icon, and the rows
/// and cells of a database. The window's undo manager, which the Edit menu and the gestures ask, hears of every step, and the buttons of a page follow this.
@MainActor
@Observable
final class PageSteps {
  struct Step {
    /// How many steps had been made when this one was, itself included.
    let number: Int
    let name: LocalizedStringResource
    fileprivate let takeBack: @MainActor () -> Void
  }

  /// The page on screen when something was begun, since a change can end after its page has gone.
  struct Turn: Equatable {
    fileprivate let number: Int
  }

  /// Every step made in any window, since they can all show the same text.
  private(set) static var made = 0

  private(set) var done: [Step] = []
  private(set) var undone: [Step] = []
  @ObservationIgnored weak var manager: UndoManager?
  @ObservationIgnored private var view: UUID?
  @ObservationIgnored private var turns = 0
  /// The step that is being taken back, and whether that is to undo it.
  @ObservationIgnored private var running: (number: Int, isUndo: Bool)?

  var turn: Turn { Turn(number: turns) }
  var ends: UndoTurn.Ends { UndoTurn.Ends(done: done.last?.number, undone: undone.last?.number) }

  /// A page comes on screen, often before the one it takes the place of has gone.
  func show(_ view: UUID) {
    guard self.view != view else { return }
    self.view = view
    clear()
  }

  /// Undo acts on what is on screen, and a page that has gone is no target for it.
  func leave(_ view: UUID) {
    guard self.view == view else { return }
    self.view = nil
    clear()
  }

  /// `name` is what the Edit menu adds to Undo. What takes a step back registers the opposite one before it returns. Gives the step's number, or nil when its page has
  /// gone meanwhile.
  @discardableResult
  func register(_ name: LocalizedStringResource, since turn: Turn, takeBack: @escaping @MainActor () -> Void) -> Int? {
    guard turn == self.turn else { return nil }
    if running == nil { Self.made += 1 }
    let step = Step(number: running?.number ?? Self.made, name: name, takeBack: takeBack)
    switch running?.isUndo {
    case true?: undone.append(step)
    case false?: done.append(step)
    case nil:
      done.append(step)
      undone = []
    }
    manager?.registerUndo(withTarget: self) { steps in steps.run(step.number) }
    manager?.setActionName(String(localized: name))
    return step.number
  }

  func undo() {
    guard let step = done.last else { return }
    // The manager keeps its own order, which the Edit menu goes on from.
    if let manager, manager.canUndo { manager.undo() } else { run(step.number) }
  }

  func redo() {
    guard let step = undone.last else { return }
    if let manager, manager.canRedo { manager.redo() } else { run(step.number) }
  }

  /// Takes one step back while it is what Undo would take next, so that it is not left to be undone again. False when something else was done since, which may be known
  /// only to the manager, such as the words typed into a field.
  func undo(step number: Int) -> Bool {
    guard let last = done.last, last.number == number else { return false }
    if let manager, manager.canUndo, manager.undoActionName != String(localized: last.name) { return false }
    undo()
    return true
  }

  private func run(_ number: Int) {
    let isUndo = done.last?.number == number
    guard isUndo || undone.last?.number == number, let step = isUndo ? done.popLast() : undone.popLast() else { return }
    running = (number, isUndo)
    defer { running = nil }
    step.takeBack()
  }

  private func clear() {
    turns += 1
    (done, undone) = ([], [])
    manager?.removeAllActions(withTarget: self)
  }
}

/// Which of a page's two histories the next Undo or Redo belongs to, so that one button takes back whatever was done last. A step of the text knows how many of the
/// others had been made before it.
nonisolated struct UndoTurn: Equatable {
  enum History { case text, page }

  /// The newest step to undo and the next to redo.
  struct Ends: Equatable {
    var done: Int?
    var undone: Int?
  }

  var text = Ends()
  var page = Ends()

  var undo: History? {
    guard let step = text.done else { return page.done == nil ? nil : .page }
    return page.done.map { step < $0 } ?? false ? .page : .text
  }

  /// The older of the two, since it was undone last. What was undone before something new was done is not offered any more.
  var redo: History? {
    let text = self.text.undone.flatMap { step in page.done.map { step < $0 } ?? false ? nil : step }
    let page = self.page.undone.flatMap { step in self.text.done.map { step <= $0 } ?? false ? nil : step }
    guard let text else { return page == nil ? nil : .page }
    return page.map { text < $0 } ?? true ? .text : .page
  }
}
