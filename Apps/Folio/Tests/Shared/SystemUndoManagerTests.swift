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
    private var targets: [String: NSObject] = [:]

    func target(_ name: String) -> NSObject {
      let target = targets[name] ?? NSObject()
      targets[name] = target
      return target
    }

    func add(_ names: String...) { for name in names { add(name, takenBackBy: "Not \(name)") } }

    /// What takes a step back has a target of its own.
    private func add(_ name: String, takenBackBy opposite: String) {
      manager.register(name, for: target(name)) { [weak self] in
        guard let self else { return }
        taken.append(name)
        (wasUndoing, wasRedoing) = (manager.isUndoing, manager.isRedoing)
        add(opposite, takenBackBy: name)
      }
    }

    /// One that is redone as nothing but a mark.
    func addMarking() {
      manager.register("Marking", for: target("Marking")) { [weak self] in
        guard let self else { return }
        manager.register("Marked", for: target("Marked")) { [weak self] in
          guard let self else { return }
          manager.register("", for: target("Mark")) {}
        }
      }
    }

    /// One that nothing is left of.
    func addSilent() { manager.register("Silent", for: target("Silent")) {} }

    func undo(_ count: Int = 1) { for _ in 0..<count { manager.undo() } }
  }

  private let steps = Steps()
  private var manager: UndoManager { steps.manager }

  @Test("should count steps made at one moment as so many")
  func shouldKeepStepsApart() {
    steps.add("A", "B", "C")
    #expect(manager.undoCount == 3)
  }

  @Test("should have no group open once a step is made")
  func shouldCloseItsGroup() {
    steps.add("A")
    #expect(manager.groupingLevel == 0)
  }

  @Test("should know whose step it undoes next")
  func shouldOfferTheLastStep() {
    steps.add("A", "B")
    #expect(manager.offers(steps.target("B"), isUndo: true))
  }

  @Test("should not take the step before the last for the next one")
  func shouldNotOfferAnEarlierStep() {
    steps.add("A", "B")
    #expect(manager.offers(steps.target("A"), isUndo: true) == false)
  }

  @Test("should know whose step it undoes once the one after it is undone")
  func shouldOfferTheStepBefore() {
    steps.add("A", "B")
    steps.undo()
    #expect(manager.offers(steps.target("A"), isUndo: true))
  }

  @Test("should know whose step it redoes next")
  func shouldOfferWhatWasUndone() {
    steps.add("A", "B")
    steps.undo(2)
    #expect(manager.offers(steps.target("Not A"), isUndo: false))
  }

  @Test("should know whose step it undoes once it was redone")
  func shouldOfferWhatWasRedone() {
    steps.add("B", "A")
    steps.undo(2)
    manager.redo()
    #expect(manager.offers(steps.target("B"), isUndo: true))
  }

  @Test("should know the mark that a redo leaves")
  func shouldOfferAMark() {
    steps.addMarking()
    steps.undo()
    manager.redo()
    #expect(manager.offers(steps.target("Mark"), isUndo: true))
  }

  @Test("should have nothing to undo once the mark of a redo is taken back")
  func shouldBeRidOfAMark() {
    steps.addMarking()
    steps.undo()
    manager.redo()
    steps.undo()
    #expect(manager.canUndo == false)
  }

  @Test("should have nothing to redo once the mark of a redo is taken back")
  func shouldNotRedoAMark() {
    steps.addMarking()
    steps.undo()
    manager.redo()
    steps.undo()
    #expect(manager.canRedo == false)
  }

  @Test("should offer the step that was redone before a mark, once that is taken back")
  func shouldOfferBelowAMark() {
    steps.add("A")
    steps.addMarking()
    // What was undone last is redone first.
    steps.undo(2)
    manager.redo()
    manager.redo()
    steps.undo()
    #expect(manager.offers(steps.target("A"), isUndo: true))
  }

  @Test("should not take what somebody else registered for a step of the page")
  func shouldNotOfferAStepOfSomebodyElse() {
    steps.add("A")
    manager.groupsByEvent = false
    manager.beginUndoGrouping()
    manager.registerUndo(withTarget: steps) { _ in }
    manager.endUndoGrouping()
    #expect(manager.offers(steps.target("A"), isUndo: true) == false)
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
    #expect(steps.taken == ["A", "Not A"])
  }

  @Test("should offer the step that was undone before a silent one")
  func shouldOfferBesideASilentStep() {
    steps.addSilent()
    steps.add("A")
    steps.undo(2)
    #expect(manager.offers(steps.target("Not A"), isUndo: false))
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
