import FolioCore
import Foundation
import ShadowAppShell
import ShadowDesignSystem
import Testing

@testable import Folio

@MainActor
@Suite("Undoing on a page", TestTimeLimit.standard)
struct PageStepsTests {
  /// A number that can be set and taken back, without a store.
  @MainActor
  private final class Dial {
    let steps = PageSteps()
    var value = 0

    func set(_ new: Int, since turn: PageSteps.Turn? = nil) {
      let old = value
      value = new
      steps.register("Turn", since: turn ?? steps.turn) { [weak self] in self?.set(old) }
    }
  }

  @Test("should undo and redo step by step, and forget what was undone once something new is done")
  func shouldStep() {
    let dial = Dial()
    #expect(dial.steps.ends == UndoTurn.Ends())
    for value in 1...3 { dial.set(value) }
    dial.steps.undo()
    dial.steps.undo()
    #expect(dial.value == 1 && dial.steps.undone.count == 2)
    dial.steps.redo()
    #expect(dial.value == 2 && dial.steps.done.count == 2 && dial.steps.undone.count == 1)
    dial.set(9)
    #expect(dial.steps.undone.isEmpty)
    for _ in 0..<4 { dial.steps.undo() }
    #expect(dial.value == 0 && dial.steps.done.isEmpty && dial.steps.undone.count == 3)
    for _ in 0..<4 { dial.steps.redo() }
    #expect(dial.value == 9 && dial.steps.undone.isEmpty)
  }

  @Test("should forget the steps of a page that has gone, whichever of two pages is told first")
  func shouldForgetAPage() {
    let dial = Dial()
    let (first, second) = (UUID(), UUID())
    dial.steps.show(first)
    dial.set(1)
    dial.steps.show(first)
    #expect(dial.steps.done.count == 1, "a page that is told twice that it is there is the same page")
    let begun = dial.steps.turn
    dial.steps.show(second)
    #expect(dial.steps.done.isEmpty)
    dial.set(2)
    dial.steps.leave(first)
    #expect(dial.steps.done.count == 1)
    dial.set(3, since: begun)
    #expect(dial.steps.done.count == 1, "a change that ends after its page has gone is no step of the next one")
    dial.steps.leave(second)
    #expect(dial.steps.done.isEmpty)
  }

  @Test("should take back whichever was done last, the text or what is around it")
  func shouldTellTheTurn() {
    func turn(text: Int?, _ textAgain: Int?, page: Int?, _ pageAgain: Int?) -> UndoTurn {
      UndoTurn(text: UndoTurn.Ends(done: text, undone: textAgain), page: UndoTurn.Ends(done: page, undone: pageAgain))
    }
    #expect(turn(text: nil, nil, page: nil, nil).undo == nil && turn(text: nil, nil, page: nil, nil).redo == nil)
    #expect(turn(text: 0, nil, page: nil, nil).undo == .text && turn(text: nil, nil, page: 1, nil).undo == .page)
    #expect(turn(text: 4, nil, page: 5, nil).undo == .page, "the fifth step was made after the words")
    #expect(turn(text: 5, nil, page: 5, nil).undo == .text)
    #expect(turn(text: nil, 4, page: nil, 5).redo == .text && turn(text: nil, 5, page: nil, 5).redo == .page, "what was done first comes back first")
    #expect(turn(text: nil, nil, page: 6, 7).redo == .page && turn(text: 6, 6, page: 6, nil).redo == .text)
    #expect(turn(text: 7, nil, page: nil, 7).redo == nil, "words were typed after the step was undone")
    #expect(turn(text: nil, 4, page: 5, nil).redo == nil, "a step was made after the words were undone")
  }

  @Test("should take back the words of a page and its icon in the order they were changed")
  func shouldMergeWithTheText() async throws {
    let bench = try await LibraryBench()
    let services = LibraryServices.make(bench.workspace, defaults: try LibraryBench.defaults())
    let window = FolioWindowModel()
    let model = PageModel(page: bench.plan, services: services, window: window)
    let following = Task { await model.follow() }
    defer { following.cancel() }
    try await LibraryBench.until { model.contents.state.value != nil }
    let showing = Task { await model.openText(isEditable: true) }
    defer { showing.cancel() }
    try await LibraryBench.until { model.editor?.phase == .ready }
    let editor = try #require(model.editor)
    window.steps.show(model.view)
    func icon() async throws -> PageIcon? { try await bench.workspace.read { try $0.page(bench.plan)?.icon } }
    func words() -> [String] { editor.editor.tree.roots.compactMap { editor.editor.tree[$0]?.text.plain }.filter { !$0.isEmpty } }

    #expect(model.undoTurn == UndoTurn())
    editor.perform { $0.insert([BlockBranch(Block(.paragraph, "One"))], at: BlockPosition(index: 0)) }
    model.setIcon(.emoji("🌿"))
    try await LibraryBench.until { try await icon() == .emoji("🌿") }
    editor.perform { $0.insert([BlockBranch(Block(.paragraph, "Two"))], at: BlockPosition(index: 0)) }
    #expect(words() == ["Two", "One"])

    model.undo()
    #expect(words() == ["One"] && model.undoTurn.undo == .page)
    model.undo()
    try await LibraryBench.until { try await icon() == nil }
    #expect(words() == ["One"] && model.undoTurn.undo == .text)
    model.undo()
    #expect(words().isEmpty && model.undoTurn.undo == nil && model.undoTurn.redo == .text)
    model.redo()
    model.redo()
    try await LibraryBench.until { try await icon() == .emoji("🌿") }
    model.redo()
    #expect(words() == ["Two", "One"] && model.undoTurn.redo == nil)
    editor.setEditable(false)
    #expect(model.undoTurn.undo == .page, "a text that is only read has nothing to take back")
    model.leave()
    #expect(window.steps.done.isEmpty)
    await editor.flush()
  }

  @Test("should pass over words another device deleted, and take back what was done before them")
  func shouldPassOverWordsThatAreGone() async throws {
    let bench = try await LibraryBench()
    let services = LibraryServices.make(bench.workspace, defaults: try LibraryBench.defaults())
    let window = FolioWindowModel()
    let model = PageModel(page: bench.plan, services: services, window: window)
    let following = Task { await model.follow() }
    defer { following.cancel() }
    try await LibraryBench.until { model.contents.state.value != nil }
    let showing = Task { await model.openText(isEditable: true) }
    defer { showing.cancel() }
    try await LibraryBench.until { model.editor?.phase == .ready }
    let editor = try #require(model.editor)
    window.steps.show(model.view)
    func icon() async throws -> PageIcon? { try await bench.workspace.read { try $0.page(bench.plan)?.icon } }

    model.setIcon(.emoji("🌿"))
    try await LibraryBench.until { try await icon() == .emoji("🌿") }
    let words = Block(.paragraph, "One")
    editor.perform { $0.insert([BlockBranch(words)], at: BlockPosition(index: 0)) }
    await editor.flush()
    let saver = EditorSaver(bench.workspace)
    var elsewhere = try await saver.open(bench.plan)
    _ = elsewhere.delete([words.id])
    _ = try await saver.save(try #require(elsewhere.beginCommit()))
    try await LibraryBench.until { !editor.editor.tree.contains(words.id) }
    #expect(editor.canUndo && model.undoTurn.undo == .text)

    model.undo()
    #expect(!editor.canUndo && model.undoTurn.undo == nil)
    try await LibraryBench.until { try await icon() == nil }
    model.redo()
    try await LibraryBench.until { try await icon() == .emoji("🌿") }
    model.leave()
    await editor.flush()
  }

  @Test("should leave no step on the next page for a value or a cover that is saved once its own page has gone")
  func shouldKeepAStepWithItsPage() async throws {
    let open = try await OpenDatabase()
    let (priority, high) = (open.bench.priority, open.bench.priorities[1])
    let row = try await open.bench.add("Row", option: 0)
    let snapshot = try await open.load()
    let (window, steps) = (open.window, open.window.steps)
    let field = try #require(snapshot.field(.property(priority)))
    func cell(since turn: PageSteps.Turn) -> EditedCell {
      EditedCell(rows: [row], field: field, value: .empty, lookup: snapshot.lookup, changes: open.model.changes, typed: nil, turn: turn) { _ in }
    }
    let model = PageModel(page: row, services: open.services, window: window)
    let following = Task { await model.follow() }
    defer { following.cancel() }
    try await LibraryBench.until { model.contents.state.value != nil }

    let begun = steps.turn
    steps.show(UUID())
    cell(since: begun).apply { writes in try await writes.set(.option(high), of: .property(priority), in: [row]) }
    model.setCover(.color(.green), since: begun)
    try await open.until(priority, of: row, is: .option(high))
    try await LibraryBench.until { try await open.bench.workspace.read { try $0.page(row)?.cover } == .color(.green) }
    cell(since: steps.turn).apply { writes in try await writes.set(nil, of: .property(priority), in: [row]) }
    try await open.until(priority, of: row, is: nil)
    try await LibraryBench.until { !steps.done.isEmpty }
    #expect(steps.done.count == 1, "only the value that was set on this page")
  }

  @Test("should undo and redo the cells of a database, and let a toast take back the last step itself")
  func shouldUndoCells() async throws {
    let open = try await OpenDatabase()
    let (priority, high, low) = (open.bench.priority, open.bench.priorities[1], open.bench.priorities[0])
    let row = try await open.bench.add("Row", option: 0)
    try await open.load()
    let steps = open.window.steps
    open.model.set(.option(high), of: .property(priority), in: [row])
    try await open.until(priority, of: row, is: .option(high))
    try await LibraryBench.until { steps.done.count == 1 }
    steps.undo()
    try await open.until(priority, of: row, is: .option(low))
    #expect(steps.done.isEmpty && steps.undone.count == 1)
    steps.redo()
    try await open.until(priority, of: row, is: .option(high))

    func isTrashed() async throws -> Bool { try await open.bench.workspace.read { try $0.page(row)?.trashedAt != nil } }
    open.model.trash([row])
    try await LibraryBench.until { steps.done.count == 2 }
    #expect(try await isTrashed())
    try await LibraryBench.until { open.window.toasts.current?.action != nil }
    open.window.toasts.current?.action?.perform()
    try await LibraryBench.until { try await !isTrashed() }
    #expect(steps.done.count == 1 && steps.undone.count == 1, "Undo has nothing left to do for it")

    open.window.toasts.dismissAll()
    open.model.trash([row])
    try await LibraryBench.until { open.window.toasts.current?.action != nil }
    let renamed = open.window.steps.register("Rename", since: steps.turn) {}
    open.window.toasts.current?.action?.perform()
    try await LibraryBench.until { try await !isTrashed() }
    #expect(renamed != nil && steps.done.last?.number == renamed, "a toast takes back what it names, and not what was done since")
  }
}
