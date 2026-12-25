import FolioCore
import Foundation
import ShadowAppShell
import ShadowDesignSystem
import Testing

@testable import Folio

@MainActor
@Suite("Undoing on a page", TestTimeLimit.standard)
struct PageStepsTests {
  /// A page as its screens open it, in one window or in more.
  @MainActor
  private final class OpenPages {
    let bench: LibraryBench
    private let services: FolioServices
    private var tasks: [Task<Void, Never>] = []

    init() async throws {
      bench = try await LibraryBench()
      services = LibraryServices.make(bench.workspace, defaults: try LibraryBench.defaults())
    }

    func show(in window: FolioWindowModel) async throws -> PageModel {
      let model = PageModel(page: bench.plan, services: services, window: window)
      model.appear()
      tasks.append(Task { await model.follow() })
      try await LibraryBench.until { model.contents.state.value != nil }
      tasks.append(Task { await model.openText(isEditable: true) })
      try await LibraryBench.until { model.editor?.phase == .ready }
      return model
    }

    func until(icon: PageIcon?) async throws { try await LibraryBench.until { try await self.bench.workspace.read { try $0.page(self.bench.plan)?.icon } == icon } }

    func close() async {
      for task in tasks { task.cancel() }
      await services.editors.flush(bench.plan)
    }
  }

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
    #expect(dial.steps.next == UndoTurn())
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
    dial.steps.show(first, text: nil)
    dial.set(1)
    dial.steps.show(first, text: nil)
    #expect(dial.steps.done.count == 1, "a page that is told twice that it is there is the same page")
    let begun = dial.steps.turn
    dial.steps.show(second, text: nil)
    #expect(dial.steps.done.isEmpty)
    dial.set(2)
    dial.steps.leave(first)
    #expect(dial.steps.done.count == 1)
    dial.set(3, since: begun)
    #expect(dial.steps.done.count == 1, "a change that ends after its page has gone is no step of the next one")
    dial.steps.leave(second)
    #expect(dial.steps.done.isEmpty)
  }

  @Test("should take back whichever was done last, and bring back whichever was undone last, the text or what is around it")
  func shouldTellTheTurn() {
    func turn(text: Int?, _ textAgain: Int?, page: Int?, _ pageAgain: Int?, newest: Int = 0) -> UndoTurn {
      UndoTurn(text: UndoTurn.Ends(done: text, undone: textAgain), page: UndoTurn.Ends(done: page, undone: pageAgain), newest: newest)
    }
    #expect(turn(text: nil, nil, page: nil, nil).undo == nil && turn(text: nil, nil, page: nil, nil).redo == nil)
    #expect(turn(text: 1, nil, page: nil, nil).undo == .text && turn(text: nil, nil, page: 1, nil).undo == .page)
    #expect(turn(text: 4, nil, page: 5, nil).undo == .page && turn(text: 5, nil, page: 4, nil).undo == .text)
    #expect(turn(text: nil, 4, page: nil, 5).redo == .page && turn(text: nil, 5, page: nil, 4).redo == .text)
    #expect(turn(text: nil, 4, page: 3, nil, newest: 3).redo == .text && turn(text: nil, 4, page: 5, nil, newest: 5).redo == nil)
    #expect(turn(text: nil, 4, page: nil, 6, newest: 5).redo == .page, "the words stay forgotten once the newer step is undone")
  }

  @Test("should take back the words of a page and its icon in the order they were changed")
  func shouldMergeWithTheText() async throws {
    let open = try await OpenPages()
    let window = FolioWindowModel()
    let model = try await open.show(in: window)
    let (editor, steps) = (try #require(model.editor), window.steps)
    func words() -> [String] { editor.editor.tree.roots.compactMap { editor.editor.tree[$0]?.text.plain }.filter { !$0.isEmpty } }

    #expect(steps.next == UndoTurn())
    editor.perform { $0.insert([BlockBranch(Block(.paragraph, "One"))], at: BlockPosition(index: 0)) }
    model.setIcon(.emoji("🌿"))
    try await open.until(icon: .emoji("🌿"))
    editor.perform { $0.insert([BlockBranch(Block(.paragraph, "Two"))], at: BlockPosition(index: 0)) }
    #expect(words() == ["Two", "One"])

    steps.undo()
    #expect(words() == ["One"] && steps.next.undo == .page)
    steps.undo()
    try await open.until(icon: nil)
    #expect(words() == ["One"] && steps.next.undo == .text)
    steps.undo()
    #expect(words().isEmpty && steps.next.undo == nil && steps.next.redo == .text)
    steps.redo()
    steps.redo()
    try await open.until(icon: .emoji("🌿"))
    steps.redo()
    #expect(words() == ["Two", "One"] && steps.next.redo == nil)
    editor.setEditable(false)
    #expect(steps.next.undo == .page, "a text that is only read has nothing to take back")
    model.leave()
    #expect(steps.next == UndoTurn())
    await open.close()
  }

  @Test("should pass over words another device deleted, and take back what was done before them")
  func shouldPassOverWordsThatAreGone() async throws {
    let open = try await OpenPages()
    let window = FolioWindowModel()
    let model = try await open.show(in: window)
    let (editor, steps) = (try #require(model.editor), window.steps)
    let manager = OpenUndoManager()
    steps.manager = manager

    model.setIcon(.emoji("🌿"))
    try await open.until(icon: .emoji("🌿"))
    let words = Block(.paragraph, "One")
    editor.perform { $0.insert([BlockBranch(words)], at: BlockPosition(index: 0)) }
    await editor.flush()
    let saver = EditorSaver(open.bench.workspace)
    var elsewhere = try await saver.open(open.bench.plan)
    _ = elsewhere.delete([words.id])
    _ = try await saver.save(try #require(elsewhere.beginCommit()))
    try await LibraryBench.until { !editor.editor.tree.contains(words.id) }
    #expect(steps.next.undo == .text)

    steps.undo()
    #expect(steps.next.undo == nil && !manager.canUndo)
    try await open.until(icon: nil)
    steps.redo()
    try await open.until(icon: .emoji("🌿"))
    model.leave()
    await open.close()
  }

  @Test("should give up an undone icon for words in the same window, and keep it for the other window on the page")
  func shouldUndoInTwoWindows() async throws {
    let open = try await OpenPages()
    let (one, other) = (FolioWindowModel(), FolioWindowModel())
    let model = try await open.show(in: one)
    let second = try await open.show(in: other)
    let editor = try #require(model.editor)
    #expect(second.editor === editor)
    let line = Block(.paragraph, "")
    func words() -> String? { editor.editor.tree[line.id]?.text.plain }

    model.setIcon(.emoji("🌿"))
    second.setCover(.color(.green))
    one.steps.undo()
    other.steps.undo()
    editor.activate(model.view)
    editor.perform { $0.insert([BlockBranch(line)], at: BlockPosition(index: 0)) }
    editor.type("Word", at: .text(line.id), selection: 4..<4, typed: false)
    #expect(one.steps.next.redo == nil && other.steps.next.redo == .page)
    one.steps.undo()
    one.steps.redo()
    #expect(words() == "Word" && one.steps.next.redo == nil && one.steps.undone.isEmpty)
    try await open.until(icon: nil)

    other.steps.undo()
    #expect(words() == "" && one.steps.next.redo == .text, "the words are the same in both windows")
    second.setIcon(.emoji("🌵"))
    #expect(other.steps.next.redo == nil && one.steps.next.redo == .text)
    one.steps.redo()
    #expect(words() == "Word")
    second.leave()
    #expect(other.steps.next == UndoTurn() && one.steps.next.undo == .text)
    model.leave()
    await open.close()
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
    steps.show(UUID(), text: nil)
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
