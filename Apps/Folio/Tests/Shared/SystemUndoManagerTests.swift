import Foundation
import Testing

@testable import Folio

/// What `PageSteps` relies on in the system's undo manager, one fact each, so that the expression that fails names it.
@MainActor
@Suite("The system's undo manager", TestTimeLimit.quick, .enabled { await StepManagers.present.contains(.system) })
struct SystemUndoManagerTests {
  /// Steps that are made anew whenever they are taken back.
  @MainActor
  private final class Steps {
    let manager = UndoManager()
    private(set) var taken: [String] = []
    private(set) var wasUndoing = false
    private(set) var wasRedoing = false

    func add(_ names: String...) {
      for name in names {
        manager.register(name, for: self) { [weak self] in
          guard let self else { return }
          taken.append(name)
          (wasUndoing, wasRedoing) = (manager.isUndoing, manager.isRedoing)
          add(name)
        }
      }
    }

    /// One that nothing is left of.
    func addSilent() { manager.register("Silent", for: self) {} }

    func undo(_ count: Int = 1) { for _ in 0..<count { manager.undo() } }
  }

  private let steps = Steps()
  private var manager: UndoManager { steps.manager }

  @Test("should count steps made at one moment as so many")
  func shouldCountWhatCanBeUndone() {
    steps.add("A", "B", "C")
    #expect(manager.undoCount == 3)
  }

  @Test("should count what can be redone")
  func shouldCountWhatCanBeRedone() {
    steps.add("A", "B", "C")
    steps.undo(2)
    #expect(manager.redoCount == 2)
  }

  @Test("should count one step less for Undo after an undo")
  func shouldCountWhatIsLeft() {
    steps.add("A", "B", "C")
    steps.undo(2)
    #expect(manager.undoCount == 1)
  }

  @Test("should have no group open once a step is made")
  func shouldCloseItsGroup() {
    steps.add("A")
    #expect(manager.groupingLevel == 0)
  }

  @Test("should have nothing to redo once something new is done")
  func shouldForgetWhatWasUndone() {
    steps.add("A")
    steps.undo()
    steps.add("B")
    #expect(manager.canRedo == false)
  }

  @Test("should have nothing to redo of a step that made nothing anew")
  func shouldKeepNoSilentStep() {
    steps.addSilent()
    steps.undo()
    #expect(manager.canRedo == false)
  }

  @Test("should have nothing to undo once its only step made nothing anew")
  func shouldBeRidOfASilentStep() {
    steps.addSilent()
    steps.undo()
    #expect(manager.canUndo == false)
  }

  @Test("should redo a step that was undone before a silent one")
  func shouldRedoBesideASilentStep() {
    steps.addSilent()
    steps.add("A")
    steps.undo(2)
    manager.redo()
    #expect(steps.taken == ["A", "A"])
  }

  @Test("should count only the step that was undone before a silent one")
  func shouldCountBesideASilentStep() {
    steps.addSilent()
    steps.add("A")
    steps.undo(2)
    #expect(manager.redoCount == 1)
  }

  @Test("should keep what can be undone when a silent step is redone")
  func shouldKeepWhatIsLeftOnRedo() {
    steps.add("A")
    manager.register("B", for: steps) { [steps] in steps.addSilent() }
    steps.undo()
    manager.redo()
    #expect(manager.undoCount == 1)
  }

  @Test("should say that it undoes while it does")
  func shouldSayThatItUndoes() {
    steps.add("A")
    steps.undo()
    #expect(steps.wasUndoing)
  }

  @Test("should say that it redoes while it does")
  func shouldSayThatItRedoes() {
    steps.add("A")
    steps.undo()
    manager.redo()
    #expect(steps.wasRedoing)
  }

  @Test("should be done when undo returns")
  func shouldBeDone() {
    steps.add("A")
    steps.undo()
    #expect(manager.isUndoing == false)
  }
}
