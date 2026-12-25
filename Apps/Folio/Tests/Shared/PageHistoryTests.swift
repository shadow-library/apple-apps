import FolioCore
import Foundation
import ShadowTestSupport
import Testing

@testable import Folio

/// The words of a page and what is around them, undone and redone as if there were one history.
@MainActor
@Suite("One history for a page", TestTimeLimit.standard)
struct PageHistoryTests {
  /// One window on a page, with a number beside the text that can be set and taken back without a store.
  @MainActor
  private final class Window {
    let steps = PageSteps()
    let view = UUID()
    let manager: (any StepManager)?
    let model: PageEditorModel
    var value = 0

    init(_ model: PageEditorModel, _ kind: StepManagers = .open) {
      self.model = model
      manager = kind.make()
      steps.manager = manager
      steps.show(view, text: model)
      model.activate(view)
    }

    /// As the Edit menu does while nothing else has the keys.
    func undoFromMenu() { if let manager { manager.undo() } else { steps.undo() } }
    func redoFromMenu() { if let manager { manager.redo() } else { steps.redo() } }

    var names: (done: [String], undone: [String]) { (manager as? OpenUndoManager)?.held ?? ([], []) }

    func set(_ new: Int) {
      let old = value
      value = new
      steps.register("Turn", since: steps.turn) { [weak self] in self?.set(old) }
    }

    /// Gives whether the words went into the step of those typed before.
    @discardableResult
    func write(_ words: String, in id: BlockID) -> Bool {
      model.activate(view)
      let made = model.editor.stepsMade
      let old = model.editor.tree[id]?.text ?? .empty
      let text = RichText(old.plain + words)
      model.type(text, over: old, at: .text(id), selection: text.length..<text.length, typed: false)
      return model.editor.stepsMade == made
    }

    func tick(_ id: BlockID) {
      model.activate(view)
      model.perform { $0.toggleCheck([id]) }
    }
  }

  private let line = Block(.paragraph, "")
  private let todo = Block(.todo, "To do")
  private let fold = Block(.toggle, "More")

  private func words(_ bench: EditorBench) -> String? { bench.model.editor.tree[line.id]?.text.plain }

  @Test("should forget what was undone around the text once something is typed, and the other way round", arguments: await StepManagers.present)
  func shouldForgetInBothHistories(_ kind: StepManagers) async throws {
    let bench = try await EditorBench([line, todo])
    try await bench.open()
    let window = Window(bench.model, kind)

    window.set(7)
    window.steps.undo()
    #expect(window.value == 0 && window.steps.next.redo == .page)
    window.write("word", in: line.id)
    #expect(window.steps.next.redo == nil && window.manager?.canRedo != true)
    window.steps.undo()
    #expect(words(bench) == "" && window.steps.next.undo == nil)
    window.steps.redo()
    #expect(words(bench) == "word" && window.value == 0 && window.steps.next.redo == nil, "the step that was given up stays away")

    window.steps.undo()
    window.set(8)
    #expect(window.steps.next.redo == nil && window.manager?.canRedo != true)
    window.steps.undo()
    window.steps.redo()
    #expect(window.value == 8 && words(bench) == "" && window.steps.next.redo == nil, "and so do the words")
  }

  @Test("should bring words back after the caret moved, a block was folded, the page was saved or another device changed it")
  func shouldKeepWhatWasUndoneOtherwise() async throws {
    let inside = Block(.paragraph, "Inside")
    let bench = try await EditorBench([line, todo, fold])
    try await bench.elsewhere { [fold] in $0.insert([BlockBranch(inside)], at: BlockPosition(parent: fold.id, index: 0)) }
    try await bench.open()
    let window = Window(bench.model)
    window.set(1)
    window.write("word", in: line.id)
    window.steps.undo()
    window.steps.undo()
    bench.model.select(.caret(todo.id, 2), in: window.view)
    bench.model.setFolded(true, fold.id)
    bench.model.perform { $0.toggle(.bold) }
    await bench.model.flush()
    try await bench.elsewhere { [todo] in $0.setText("Elsewhere", of: .text(todo.id), selection: 0..<0, at: .now) }
    try await bench.until { bench.shown(todo.id) == "Elsewhere" }
    #expect(window.names.undone == ["", "Turn"])
    window.steps.redo()
    window.steps.redo()
    #expect(window.value == 1 && words(bench) == "word" && window.steps.next.redo == nil)
  }

  @Test("should take words typed after a step around them for a step of their own")
  func shouldEndTyping() async throws {
    let bench = try await EditorBench([line])
    try await bench.open()
    let window = Window(bench.model)
    window.write("one", in: line.id)
    let next = window.steps.next
    window.write("two", in: line.id)
    #expect(window.steps.next == next, "what offers Undo is not drawn anew with every letter")
    window.set(1)
    window.write("three", in: line.id)
    #expect(window.names.done == ["", "Turn", ""])
    window.steps.undo()
    #expect(words(bench) == "onetwo" && window.value == 1)
    window.steps.undo()
    window.write("four", in: line.id)
    window.steps.undo()
    #expect(words(bench) == "onetwo" && window.value == 0, "undoing a step ends the typing before it as well")
    window.steps.undo()
    #expect(words(bench) == "" && window.steps.next.undo == nil)
  }

  @Test("should undo the same steps from the Edit menu as from the text, named after what they take back", arguments: await StepManagers.present.filter { $0 != .none })
  func shouldKeepTheManagersOrder(_ kind: StepManagers) async throws {
    let bench = try await EditorBench([line, todo])
    try await bench.open()
    let window = Window(bench.model, kind)
    window.write("one", in: line.id)
    window.set(1)
    window.tick(todo.id)
    let manager = try #require(window.manager)
    let text = window.steps.textUndo
    #expect(manager.names.undo == "" && text.undoName() == nil)
    manager.undo()
    #expect(bench.model.editor.tree[todo.id]?.isChecked == false && manager.names.undo == "Turn")
    #expect(text.undoName().map { String(localized: $0) } == "Turn" && window.steps.next.undo == .page)
    text.undo()
    #expect(window.value == 0 && manager.names.redo == "Turn" && manager.canUndo && text.undoName() == nil)
    #expect(text.redoName().map { String(localized: $0) } == "Turn")
    manager.undo()
    #expect(words(bench) == "" && !manager.canUndo && window.steps.next.undo == nil)
    text.redo()
    manager.redo()
    text.redo()
    #expect(words(bench) == "one" && window.value == 1 && bench.model.editor.tree[todo.id]?.isChecked == true)
    #expect(!manager.canRedo && window.steps.next.redo == nil && manager.canUndo)
  }

  @Test("should pass over what a field typed into the manager, which is no step of the page")
  func shouldPassOverAField() async throws {
    let bench = try await EditorBench([line])
    try await bench.open()
    let window = Window(bench.model)
    let field = NSObject()
    var typed = 0
    window.write("one", in: line.id)
    window.set(1)
    window.manager?.register("Typing", for: field) { typed -= 1 }
    window.steps.undo()
    #expect(window.value == 0 && typed == 0 && window.names.done == ["", "Turn", "Typing"], "what lies under the words of the field waits there")
    window.steps.redo()
    #expect(window.value == 1 && window.names.done == ["", "Turn", "Typing", "Turn"], "redone past the manager, the step is a new one for it")
    window.steps.undo()
    (window.manager as? OpenUndoManager)?.removeAllActions(withTarget: field)
    window.steps.undo()
    #expect(words(bench) == "" && window.manager?.canUndo == false && window.names.undone == ["Turn", ""])
  }

  @Test("should not type words into a field again that were undone there, once a step beside them is redone")
  func shouldLeaveUndoneWordsOfAField() async throws {
    let bench = try await EditorBench([line])
    try await bench.open()
    let window = Window(bench.model)
    let field = NSObject()
    var isTyped = true
    window.set(1)
    window.steps.undo()
    window.manager?.register("Typing", for: field) {
      isTyped = false
      window.manager?.register("Typing", for: field) { isTyped = true }
    }
    window.undoFromMenu()
    #expect(!isTyped)
    window.steps.redo()
    #expect(window.value == 1)
    #expect(!isTyped)
  }

  @Test("should not take back the words of a field with a step that was made while they were typed")
  func shouldLeaveTheWordsBesideAStep() async throws {
    let bench = try await EditorBench([line])
    try await bench.open()
    let window = Window(bench.model)
    let field = NSObject()
    var isTyped = true
    window.manager?.register("Typing", for: field) { isTyped = false }
    (window.manager as? OpenUndoManager)?.isHeldOpen = true
    window.set(1)
    (window.manager as? OpenUndoManager)?.isHeldOpen = false
    window.steps.undo()
    #expect(window.value == 0)
    window.steps.leave(window.view)
    #expect(isTyped)
  }

  @Test("should leave the icon alone when the words of a field are undone together with a step that is gone")
  func shouldUndoOnlyTheWordsBesideAStepThatIsGone() async throws {
    let bench = try await EditorBench([line])
    try await bench.open()
    let (window, other) = (Window(bench.model), Window(bench.model))
    let field = NSObject()
    var isTyped = true
    window.set(1)
    window.manager?.register("Typing", for: field) { isTyped = false }
    (window.manager as? OpenUndoManager)?.isHeldOpen = true
    window.write("one", in: line.id)
    (window.manager as? OpenUndoManager)?.isHeldOpen = false
    other.steps.undo()
    #expect(words(bench) == "")
    window.undoFromMenu()
    #expect(!isTyped)
    #expect(window.value == 1)
  }

  @Test("should leave the words of a field that are redone together with a step that is gone")
  func shouldLeaveRedoneWordsBesideAStepThatIsGone() async throws {
    let bench = try await EditorBench([line, todo])
    try await bench.open()
    let window = Window(bench.model)
    let field = NSObject()
    var isTyped = true
    func change(to new: Bool) {
      isTyped = new
      window.manager?.register("Typing", for: field) { change(to: !new) }
    }
    change(to: true)
    (window.manager as? OpenUndoManager)?.isHeldOpen = true
    window.tick(todo.id)
    (window.manager as? OpenUndoManager)?.isHeldOpen = false
    window.undoFromMenu()
    #expect(!isTyped)
    await bench.model.flush()
    try await bench.elsewhere { [todo] in $0.delete([todo.id]) }
    try await bench.until { !bench.model.editor.tree.contains(todo.id) }
    window.redoFromMenu()
    // What is gone is swept on the next turn.
    try await Task.sleep(for: .milliseconds(20))
    #expect(isTyped)
  }

  @Test("should leave nothing in the menu once the words of a field are gone that lay over a step already taken back")
  func shouldTidyUpAfterAField() async throws {
    let bench = try await EditorBench([line])
    try await bench.open()
    let window = Window(bench.model)
    let field = NSObject()
    window.set(1)
    window.manager?.register("Typing", for: field) {}
    window.steps.undo()
    #expect(window.value == 0 && window.names.done == ["Turn", "Typing"])
    (window.manager as? OpenUndoManager)?.removeAllActions(withTarget: field)
    window.steps.fieldLeft()
    try await bench.until { window.manager?.canUndo == false }
  }

  @Test("should pass over a step that has nothing to take back any more", arguments: await StepManagers.present)
  func shouldPassOverAnEmptyStep(_ kind: StepManagers) async throws {
    let bench = try await EditorBench([line])
    try await bench.open()
    let window = Window(bench.model, kind)
    window.write("one", in: line.id)
    window.steps.register("Title", since: window.steps.turn) {}
    window.steps.undo()
    #expect(words(bench) == "" && window.steps.next.undo == nil)
    #expect(window.manager?.canUndo != true)
    window.steps.redo()
    #expect(words(bench) == "one" && window.steps.next.redo == nil)
  }

  @Test(
    "should go on with what was done before a step of the text that another device left nothing of, not with older words",
    arguments: await StepManagers.present, [false, true])
  func shouldKeepTheOrderPastAStepThatIsGone(_ kind: StepManagers, _ usesMenu: Bool) async throws {
    let bench = try await EditorBench([line, todo])
    try await bench.open()
    let window = Window(bench.model, kind)
    let undo = { usesMenu ? window.undoFromMenu() : window.steps.undo() }
    let redo = { usesMenu ? window.redoFromMenu() : window.steps.redo() }
    window.write("one", in: line.id)
    window.set(1)
    window.tick(todo.id)
    await bench.model.flush()
    try await bench.elsewhere { [todo] in $0.delete([todo.id]) }
    try await bench.until { !bench.model.editor.tree.contains(todo.id) }
    undo()
    #expect(window.value == 0 && words(bench) == "one" && window.steps.next.undo == .text)
    undo()
    #expect(words(bench) == "" && window.steps.next.undo == nil)
    redo()
    redo()
    #expect(words(bench) == "one" && window.value == 1 && window.steps.next.redo == nil)
    try await bench.until { window.manager?.canRedo != true }
  }

  @Test(
    "should go on with what was undone before a step of the text that another device left nothing of", arguments: await StepManagers.present, [false, true])
  func shouldRedoInOrderPastAStepThatIsGone(_ kind: StepManagers, _ usesMenu: Bool) async throws {
    let bench = try await EditorBench([line, todo])
    try await bench.open()
    let window = Window(bench.model, kind)
    window.tick(todo.id)
    window.set(1)
    window.write("one", in: line.id)
    for _ in 0..<3 { window.steps.undo() }
    await bench.model.flush()
    try await bench.elsewhere { [todo] in $0.delete([todo.id]) }
    try await bench.until { !bench.model.editor.tree.contains(todo.id) }
    if usesMenu { window.redoFromMenu() } else { window.steps.redo() }
    #expect(window.value == 1 && words(bench) == "" && window.steps.next.redo == .text && window.steps.next.undo == .page)
    if usesMenu { window.redoFromMenu() } else { window.steps.redo() }
    #expect(words(bench) == "one" && window.steps.next.redo == nil)
    try await bench.until { window.manager?.canRedo != true }
  }

  @Test("should leave the manager nothing to undo once all that is left of the page's steps is taken back", arguments: await StepManagers.present, [false, true])
  func shouldLeaveNothingToUndo(_ kind: StepManagers, _ usesMenu: Bool) async throws {
    let bench = try await EditorBench([line, todo])
    try await bench.open()
    let window = Window(bench.model, kind)
    window.write("one", in: line.id)
    window.set(1)
    window.tick(todo.id)
    await bench.model.flush()
    try await bench.elsewhere { [todo] in $0.delete([todo.id]) }
    try await bench.until { !bench.model.editor.tree.contains(todo.id) }
    for _ in 0..<2 { if usesMenu { window.undoFromMenu() } else { window.steps.undo() } }
    #expect(words(bench) == "" && window.value == 0)
    try await bench.until { window.manager?.canUndo != true }
  }

  @Test("should offer the steps of a text only while it can be changed")
  func shouldLeaveALockedTextAlone() async throws {
    let bench = try await EditorBench([line])
    try await bench.open()
    let window = Window(bench.model)
    window.set(1)
    window.write("one", in: line.id)
    bench.model.setEditable(false)
    #expect(window.steps.next.undo == .page && window.names.done == ["Turn"])
    window.undoFromMenu()
    #expect(window.value == 0 && words(bench) == "one" && window.steps.next.undo == nil)
    bench.model.setEditable(true)
    window.steps.undo()
    #expect(words(bench) == "")
  }

  @Test("should go back from the menu only as far as the text does, which keeps so many steps")
  func shouldKeepTheLimit() async throws {
    let bench = try await EditorBench([todo])
    try await bench.open()
    let window = Window(bench.model)
    window.tick(todo.id)
    window.set(1)
    for _ in 0..<EditorState.undoLimit { window.tick(todo.id) }
    for _ in 0...EditorState.undoLimit { window.undoFromMenu() }
    #expect(window.value == 0 && window.steps.next.undo == nil)
    try await bench.until { window.manager?.canUndo == false }
  }

  // Two windows

  @Test("should share the words between two windows, and leave each what else was done in it")
  func shouldShareTheText() async throws {
    let bench = try await EditorBench([line, todo])
    try await bench.open()
    let (one, other) = (Window(bench.model), Window(bench.model))
    one.write("word", in: line.id)
    #expect(one.names.done == [""] && other.names.done.isEmpty && other.steps.next.undo == .text)
    other.set(2)
    #expect(one.steps.next.undo == .text && other.steps.next.undo == .page)
    other.steps.undo()
    other.steps.undo()
    #expect(words(bench) == "" && other.value == 0 && other.steps.next.undo == nil)
    #expect(one.steps.next == UndoTurn(text: one.steps.next.text, newest: one.steps.next.newest) && one.steps.next.undo == nil && one.steps.next.redo == .text)
    #expect(one.manager?.canUndo == false, "the other window took back what was done here")
    one.steps.redo()
    #expect(words(bench) == "word" && other.steps.next.undo == .text && other.steps.next.redo == .page)
  }

  @Test("should leave the menu of a window nothing to undo once the other window took back what was done in it", .enabled { await StepManagers.present.contains(.system) })
  func shouldLeaveNothingForTheOtherWindow() async throws {
    let bench = try await EditorBench([line])
    try await bench.open()
    let (one, other) = (Window(bench.model, .system), Window(bench.model, .system))
    one.write("word", in: line.id)
    other.steps.undo()
    #expect(one.manager?.canUndo == false)
  }

  @Test("should forget what was undone only in the window where something new is done, and undone words everywhere once something is typed")
  func shouldForgetForOneWindow() async throws {
    let bench = try await EditorBench([line, todo])
    try await bench.open()
    let (one, other) = (Window(bench.model), Window(bench.model))
    other.set(2)
    other.steps.undo()
    one.write("word", in: line.id)
    #expect(one.steps.next.redo == nil && other.steps.next.redo == .page)
    other.steps.redo()
    #expect(other.value == 2 && other.steps.next.undo == .page, "it was redone after the words were typed")
    other.steps.undo()

    one.steps.undo()
    one.set(1)
    #expect(one.steps.next.redo == nil && one.manager?.canRedo != true && other.steps.next.redo == .text, "the words were undone last, and are not gone for the other window")
    one.steps.redo()
    #expect(words(bench) == "")
    other.steps.redo()
    #expect(words(bench) == "word" && one.steps.next.undo == .text)
    other.steps.undo()
    #expect(one.steps.next.redo == .text, "what is undone after the new step can be redone in both")
    one.tick(todo.id)
    #expect(one.steps.next.redo == nil && other.steps.next.redo == .page)
    one.steps.undo()
    one.steps.undo()
    #expect(one.value == 0 && one.steps.next.undo == nil && words(bench) == "")
  }

  @Test("should not go from the Edit menu past what was done in the window to older words of the other one")
  func shouldKeepTheOrderAfterTheOtherWindow() async throws {
    let bench = try await EditorBench([line, todo])
    try await bench.open()
    let (one, other) = (Window(bench.model), Window(bench.model))
    other.write("word", in: line.id)
    one.set(1)
    one.tick(todo.id)
    other.steps.undo()
    #expect(bench.model.editor.tree[todo.id]?.isChecked == false && one.steps.next.undo == .page)
    one.undoFromMenu()
    #expect(one.value == 0 && words(bench) == "word")
  }

  @Test("should count what is done without the caret to the window it is done in, and not to the one with the caret")
  func shouldKnowTheWindowWithoutACaret() async throws {
    let bench = try await EditorBench([line, todo])
    try await bench.open()
    let (one, other) = (Window(bench.model), Window(bench.model))
    let context = BlockContext(model: bench.model, surface: BlockSurface(), view: other.view, layout: PageLayout(), isCompact: false)
    let find = FindModel(view: other.view)
    find.replacement = "Done"
    one.write("One", in: line.id)
    find.show(on: bench.model)
    find.text = "To do"
    try await bench.until { find.count == 1 }
    for change in [{ context.perform(caret: .stays) { [todo] in $0.toggleCheck([todo.id]) } }, { #expect(find.replaceAll() == 1) }] {
      for window in [one, other] {
        window.set(1)
        window.steps.undo()
      }
      one.write(" more", in: line.id)
      one.set(2)
      one.steps.undo()
      change()
      #expect(other.steps.next.redo == nil && other.names.done.last == "" && one.steps.next.redo == .page)
    }
  }

  @Test("should put what a sheet or the selection bar does where the caret of its own window is, as a step of that window")
  func shouldKnowTheWindowOfASheet() async throws {
    let bench = try await EditorBench([line, todo])
    try await bench.open()
    let (one, other) = (Window(bench.model), Window(bench.model))
    let context = BlockContext(model: bench.model, surface: BlockSurface(), view: one.view, layout: PageLayout(), isCompact: false)
    one.write("One", in: line.id)
    for window in [one, other] {
      window.set(1)
      window.steps.undo()
    }
    other.write(" two", in: todo.id)
    other.set(2)
    other.steps.undo()
    #expect(one.steps.next.redo == .page && other.steps.next.redo == .page)
    context.activated().insert(Block(.bookmark))
    let tree = bench.model.editor.tree
    #expect(tree.roots.map { tree[$0]?.type.known } == [.paragraph, .bookmark, .todo], "not after the block the other window is in")
    #expect(one.steps.next.redo == nil && other.steps.next.redo == .page)
  }

  @Test("should forget words for good that were undone in the only window")
  func shouldForgetForGood() async throws {
    let bench = try await EditorBench([line])
    try await bench.open()
    let window = Window(bench.model)
    window.write("word", in: line.id)
    window.steps.undo()
    window.set(1)
    window.steps.leave(window.view)
    window.steps.show(window.view, text: bench.model)
    #expect(window.steps.next == UndoTurn(), "coming back to the page does not bring them back either")
  }

  // Against one stack

  /// What a single history is: a list of what was done, and one of what was undone.
  private struct Stack {
    struct State: Equatable {
      var words = ""
      var isChecked = false
      var value = 0
    }

    var state = State()
    private(set) var done: [(before: State, name: String)] = []
    private(set) var undone: [(after: State, name: String)] = []
    /// Whether words that are typed now can go into the last step. Whether they do is a question of the pause before them.
    private(set) var isTyping = false

    mutating func make(_ name: String, isTyping: Bool = false, goesOn: Bool = false, _ change: (inout State) -> Void) {
      if !goesOn { done.append((state, name)) }
      undone = []
      self.isTyping = isTyping
      change(&state)
    }

    mutating func undo() {
      guard let step = done.popLast() else { return }
      isTyping = false
      undone.append((state, step.name))
      state = step.before
    }

    mutating func redo() {
      guard let step = undone.popLast() else { return }
      isTyping = false
      done.append((state, step.name))
      state = step.after
    }
  }

  @Test("should do as a single history does, whatever is done in whichever order", arguments: await StepManagers.present, 0..<12)
  func shouldBeOneStack(_ kind: StepManagers, _ seed: UInt64) async throws {
    var generator = SeededGenerator(seed: seed)
    let bench = try await EditorBench([line, todo, fold])
    try await bench.open()
    let window = Window(bench.model, kind)
    var stack = Stack()
    for number in 1...250 {
      let choice = Int.random(in: 0..<20, using: &generator)
      switch choice {
      case 0...3:
        let goesOn = window.write("\(number) ", in: line.id)
        try #require(!goesOn || stack.isTyping, "typing at \(number)")
        stack.make("", isTyping: true, goesOn: goesOn) { $0.words += "\(number) " }
      case 4, 5:
        window.tick(todo.id)
        stack.make("") { $0.isChecked.toggle() }
      case 6...8:
        window.set(number)
        stack.make("Turn") { $0.value = number }
      case 9: bench.model.select(.caret([line.id, todo.id].randomElement(using: &generator) ?? line.id, 0), in: window.view)
      case 10: bench.model.setFolded(Bool.random(using: &generator), fold.id)
      case 11: await bench.model.flush()
      case 12...14:
        window.steps.undo()
        stack.undo()
      case 15, 16:
        window.undoFromMenu()
        stack.undo()
      case 17, 18:
        window.steps.redo()
        stack.redo()
      default:
        window.redoFromMenu()
        stack.redo()
      }
      let last = "after \(number), which was \(choice)"
      let tree = bench.model.editor.tree
      try #require(Stack.State(words: tree[line.id]?.text.plain ?? "", isChecked: tree[todo.id]?.isChecked ?? false, value: window.value) == stack.state, "\(last)")
      try #require((window.steps.next.undo != nil) == !stack.done.isEmpty && (window.steps.next.redo != nil) == !stack.undone.isEmpty, "\(last)")
      let names = window.names
      try #require(kind != .open || names.done == stack.done.map(\.name) && names.undone == stack.undone.map(\.name), "\(last)")
    }
  }

  /// The rule for a page in two windows: one stack for the words, one in each window for the rest, and whatever was done or undone last comes first.
  private struct Stacks {
    struct Step {
      var time: Int
      let other: String
    }

    struct Pile {
      var state: String
      var done: [Step] = []
      var undone: [Step] = []

      mutating func make(_ new: String, at time: Int, goesOn: Bool = false) {
        if !goesOn { done.append(Step(time: time, other: state)) }
        undone = []
        state = new
      }

      mutating func undo(at time: Int) {
        guard let step = done.popLast() else { return }
        undone.append(Step(time: time, other: state))
        state = step.other
      }

      mutating func redo(at time: Int) {
        guard let step = undone.popLast() else { return }
        done.append(Step(time: time, other: state))
        state = step.other
      }
    }

    var text = Pile(state: " false")
    var pages = [Pile(state: "0"), Pile(state: "0")]
    var newest = [0, 0]
    var time = 0

    func undo(in window: Int) -> UndoTurn.History? {
      let (words, page) = (text.done.last?.time ?? 0, pages[window].done.last?.time ?? 0)
      return words == page ? nil : words > page ? .text : .page
    }

    func redo(in window: Int) -> UndoTurn.History? {
      let (words, page) = (text.undone.last?.time ?? 0, pages[window].undone.last?.time ?? 0)
      let seen = words > newest[window] ? words : 0
      return seen == page ? nil : seen > page ? .text : .page
    }

    mutating func write(_ new: String, in window: Int, goesOn: Bool = false) {
      time += 1
      text.make(new, at: time, goesOn: goesOn)
      guard !goesOn else { return }
      newest[window] = time
      pages[window].undone = []
    }

    mutating func set(_ new: String, in window: Int) {
      time += 1
      pages[window].make(new, at: time)
      newest[window] = time
    }

    mutating func undo(_ window: Int) {
      time += 1
      switch undo(in: window) {
      case .text: text.undo(at: time)
      case .page: pages[window].undo(at: time)
      case nil: break
      }
    }

    mutating func redo(_ window: Int) {
      time += 1
      switch redo(in: window) {
      case .text: text.redo(at: time)
      case .page: pages[window].redo(at: time)
      case nil: break
      }
    }
  }

  @Test("should keep the rule for two windows, whatever is done in whichever order", arguments: await StepManagers.present, 0..<12)
  func shouldKeepTheRuleForTwoWindows(_ kind: StepManagers, _ seed: UInt64) async throws {
    var generator = SeededGenerator(seed: seed)
    let bench = try await EditorBench([line, todo])
    try await bench.open()
    let windows = [Window(bench.model, kind), Window(bench.model, kind)]
    var stacks = Stacks()
    func text() -> String { "\(words(bench) ?? "") \(bench.model.editor.tree[todo.id]?.isChecked ?? false)" }
    for number in 1...250 {
      let index = Int.random(in: 0...1, using: &generator)
      let (window, choice) = (windows[index], Int.random(in: 0..<16, using: &generator))
      switch choice {
      case 0...3:
        let goesOn = window.write("\(number) ", in: line.id)
        stacks.write(text(), in: index, goesOn: goesOn)
      case 4:
        window.tick(todo.id)
        stacks.write(text(), in: index)
      case 5...7:
        window.set(number)
        stacks.set("\(number)", in: index)
      case 8...12:
        window.steps.undo()
        stacks.undo(index)
      default:
        window.steps.redo()
        stacks.redo(index)
      }
      let last = "after \(number), which was \(choice) in \(index)"
      try #require(text() == stacks.text.state && windows.map { "\($0.value)" } == stacks.pages.map(\.state), "\(last)")
      for (index, window) in windows.enumerated() {
        try #require(window.steps.next.undo == stacks.undo(in: index) && window.steps.next.redo == stacks.redo(in: index), "\(last), in \(index)")
      }
    }
  }

  @Test("should always offer what then changes something, and nothing after something new, in each of two windows", arguments: 0..<12)
  func shouldKeepItsWordInTwoWindows(_ seed: UInt64) async throws {
    var generator = SeededGenerator(seed: seed)
    let bench = try await EditorBench([line, todo])
    try await bench.open()
    let windows = [Window(bench.model), Window(bench.model)]
    func state() -> [String] {
      let tree = bench.model.editor.tree
      return [tree[line.id]?.text.plain ?? "", "\(tree[todo.id]?.isChecked ?? false)"] + windows.map { "\($0.value)" }
    }
    for number in 1...250 {
      let window = windows[Int.random(in: 0...1, using: &generator)]
      let before = state()
      let choice = Int.random(in: 0..<14, using: &generator)
      switch choice {
      case 0...2: window.write("\(number) ", in: line.id)
      case 3: window.tick(todo.id)
      case 4...5: window.set(number)
      case 6...8:
        guard window.steps.next.undo != nil else { continue }
        window.steps.undo()
        try #require(state() != before && window.steps.next.redo != nil, "undoing at \(number)")
        let undone = state()
        window.steps.redo()
        try #require(state() == before, "redoing at \(number)")
        window.steps.undo()
        try #require(state() == undone, "undoing again at \(number)")
      case 9:
        guard window.manager?.canUndo == true else { continue }
        window.undoFromMenu()
      case 10:
        guard window.manager?.canRedo == true else { continue }
        window.redoFromMenu()
      default:
        guard window.steps.next.redo != nil else { continue }
        window.steps.redo()
      }
      try #require(state() != before, "\(choice) at \(number) did nothing")
      if choice < 6 { try #require(window.steps.next.redo == nil && window.manager?.canRedo != true && window.steps.next.undo != nil, "\(choice) at \(number)") }
    }
  }
}
