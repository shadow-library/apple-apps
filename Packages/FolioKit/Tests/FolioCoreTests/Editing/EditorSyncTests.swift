import Foundation
import GRDB
import ShadowStore
import Testing

@testable import FolioCore

@Suite("Editor and store", TestTimeLimit.standard)
struct EditorSyncTests {
  @Test func shouldFollowAnotherDeviceAndKeepTheCaretWithItsWords() {
    var editor = EditorState(sketch: "p one two\np other\np gone")
    let (first, gone) = (editor.id("one two"), editor.id("gone"))
    editor.caret("one two", 5)
    var stored = editor.tree
    stored.update(first) { $0.text = "zero one two" }
    let hasChanged = editor.rebase(onto: StoredBlocks(stored))
    #expect(hasChanged && editor.selection == .caret(first, 10) && !editor.isDirty && !editor.canUndo)
    editor.select(.caret(gone, 2))
    stored.remove(gone)
    editor.rebase(onto: StoredBlocks(stored))
    #expect(editor.selection == .caret(editor.id("other"), 5))
    #expect(editor.rebase(onto: StoredBlocks(stored)) == false)
    #expect(editor.rebase(onto: StoredBlocks(BlockTree(.new()))) == false, "another page's blocks are not taken")
  }

  @Test(arguments: [
    ("abc", "abcd", 3, 3), ("abc", "xabc", 1, 2), ("abcdef", "abXYef", 3, 3), ("abcdef", "af", 3, 1), ("abcdef", "", 4, 0), ("aaaa", "aaa", 4, 3), ("ab", "ab", 1, 1),
  ])
  func shouldMoveAnOffsetWithTheText(_ old: String, _ new: String, _ offset: Int, _ expected: Int) {
    #expect(RichText(old).offset(offset, in: RichText(new)) == expected)
  }

  @Test func shouldNotTakeBackAnotherDevicesEditWhenUndoing() {
    var editor = EditorState(sketch: "p one\np two")
    let (one, two) = (editor.id("one"), editor.id("two"))
    editor.caret("one", 3)
    editor.type("!")
    editor.turnInto(.heading1, [two])
    var stored = editor.tree
    stored.update(one) { $0.text = "theirs" }
    stored.update(two) { $0.text = "two more" }
    editor.rebase(onto: StoredBlocks(stored))
    editor.undo()
    #expect(editor.sketch == "p one!\np two more", "what was edited here and not stored yet stays")
    editor.undo()
    #expect(editor.sketch == "p one\np two more")

    var saved = EditorState(sketch: "p one\np two")
    let first = saved.id("one")
    saved.caret("one", 3)
    saved.type("!")
    if saved.beginCommit() != nil { saved.committed(CommitReceipt(versions: [:])) }
    stored = saved.tree
    stored.update(first) { $0.text = "theirs" }
    saved.rebase(onto: StoredBlocks(stored))
    #expect(saved.undo() == nil && saved.sketch == "p theirs\np two", "a stored edit that was replaced since is not brought back")
  }

  @Test func shouldNotTakeARemoteChangeIntoATypingStep() {
    var editor = EditorState(sketch: "todo one")
    let id = editor.id("one")
    editor.caret("one", 3)
    editor.type("a")
    var stored = editor.base
    stored.update(id) { $0.isChecked = true }
    editor.rebase(onto: StoredBlocks(stored))
    editor.type("b")
    editor.undo()
    editor.undo()
    #expect(editor.sketch == "done one")
  }

  @Test func shouldCountOnlyWhatWasWrittenAsStored() {
    var editor = EditorState(sketch: "p one\np two")
    #expect(editor.beginCommit() == nil)
    editor.caret("one", 3)
    editor.type("1")
    let commit = editor.beginCommit()
    #expect(commit != nil && editor.beginCommit() == nil && editor.isSaving)
    editor.type("2")
    editor.caret("two", 3)
    editor.type("3")
    var remote = editor.base
    remote.update(editor.id("two3")) { $0.attributes.color = .red }
    #expect(editor.rebase(onto: StoredBlocks(remote)) == false, "it waits for the save")
    editor.committed(CommitReceipt(versions: [editor.id("one12"): TextVersion(["a": 1])]))
    #expect(editor.sketch == "p one12\np two3" && editor.dirtyBlocks.count == 2)
    #expect(editor.tree[editor.id("two3")]?.attributes.color == .red)
    #expect(editor.tree.versions[editor.id("one12")] == TextVersion(["a": 1]))
    editor.type("!")
    editor.undo()
    editor.undo()
    #expect(editor.sketch == "p one12\np two")
  }

  @Test func shouldPassOverAReadingFromBeforeItsLastSave() async throws {
    let desk = try TestDesk()
    let page = try await desk.addPage("Page", Sketch.branches("p one"))
    let saver = EditorSaver(desk.workspace)
    var editor = try await saver.open(page)
    var changes = saver.changes(of: page).makeAsyncIterator()
    let old = try #require(try await changes.next())
    editor.caret("one", 3)
    editor.type("!")
    try await editor.save(with: saver)
    #expect(!editor.isDirty)
    #expect(!editor.rebase(onto: old) && editor.sketch == "p one!")
    let new = try #require(try await changes.next())
    #expect(new.tree == editor.tree && new != old)
    #expect(editor.rebase(onto: new) == false)
  }

  @Test func shouldKeepEverythingWhenASaveFails() async throws {
    let desk = try TestDesk()
    let saver = EditorSaver(desk.workspace)
    let missing = PageID.new()
    do {
      _ = try await saver.open(missing)
      Issue.record("A page that is not there was opened")
    } catch {
      #expect(error.reason == .absent)
    }
    var editor = EditorState(BlockTree(missing))
    editor.focusEnd()
    editor.type("words")
    await #expect(throws: FolioError.self) { try await editor.save(with: saver) }
    #expect(editor.isDirty && !editor.isSaving && editor.beginCommit() != nil)
  }

  @Test func shouldKeepAConflictingTextOnlyWhenItWasNotSeen() async throws {
    let (desk, other) = (try TestDesk(), try TestDesk(seed: 2))
    let page = try await desk.addPage("Page", Sketch.branches("p start"))
    try await desk.send(to: other)
    let (saver, theirs) = (EditorSaver(desk.workspace), EditorSaver(other.workspace))
    var (mine, second) = (try await saver.open(page), try await theirs.open(page))
    mine.caret("start", 5)
    mine.type(" mine")
    try await mine.save(with: saver)
    mine.type(" too")
    try await mine.save(with: saver)
    try await desk.send(to: other)
    second.rebase(onto: try await theirs.open(page).stored)
    second.type("!")
    #expect(second.sketch == "p start mine too")
    second.focusEnd()
    second.select(.caret(second.tree.roots[0], 0))
    second.type(">")
    try await second.save(with: theirs)
    try await other.send(to: desk)
    mine.rebase(onto: try await saver.open(page).stored)
    #expect(mine.sketch.hasPrefix("p >start mine too"))
    #expect(try await desk.workspace.read { try $0.conflicts(on: page) }.isEmpty)
    #expect(try await !desk.workspace.store.read { transaction in try transaction.database.tableExists(LostTextTable.name) })
  }

  /// A text view that is composing goes on from the text it has while another one is stored.
  @Test func shouldKeepATextThatArrivedUnderTypingWhichNeverSawIt() async throws {
    let desk = try TestDesk()
    let page = try await desk.addPage("Page", Sketch.branches("p start\ntable a\n  row a=one"))
    let saver = EditorSaver(desk.workspace)
    var editor = try await saver.open(page)
    let (line, row) = (editor.id("start"), editor.tree.ordered[2])
    let places = [TextPlace.text(line), .cell(row, column: "a")]
    try await desk.edit(page) { tree in
      tree.setText("start from there", at: places[0])
      tree.setText("one from there", at: places[1])
    }
    editor.rebase(onto: try await saver.open(page).stored)
    editor.setText("start here", of: places[0], over: "start", selection: 10..<10, at: desk.now)
    editor.setText("one here", of: places[1], over: "one", selection: 8..<8, at: desk.now)
    editor.setText("one here!", of: places[1], over: "one here", selection: 9..<9, at: desk.now)
    try await editor.save(with: saver)
    let kept = { try await desk.workspace.read { try $0.conflicts(on: page) }.map(\.text.plain).sorted() }
    #expect(editor.sketch == "p start here\ntable a\n  row a=one here!")
    #expect(try await kept() == ["one from there", "start from there"])

    editor.setText("start here, on", of: places[0], over: "start here", selection: 14..<14, at: desk.now)
    try await editor.save(with: saver)
    #expect(try await kept().count == 2, "what was written here is known")
  }

  @Test func shouldCountATextAsReadOnceItIsBackOnScreen() async throws {
    let desk = try TestDesk()
    let page = try await desk.addPage("Page", Sketch.branches("p start"))
    let saver = EditorSaver(desk.workspace)
    var editor = try await saver.open(page)
    let line = editor.id("start")
    try await desk.edit(page) { $0.setText("start there", at: .text(line)) }
    editor.rebase(onto: try await saver.open(page).stored)
    editor.setText("start here", of: .text(line), over: "start", selection: 10..<10, at: desk.now)
    editor.undo()
    #expect(editor.sketch == "p start there" && !editor.isDirty)
    editor.setText("start there!", of: .text(line), over: "start there", selection: 12..<12, at: desk.now)
    try await editor.save(with: saver)
    #expect(try await desk.workspace.read { try $0.conflicts(on: page) }.isEmpty)
  }

  @Test func shouldSaveWhenTypingPausesOrGoesOnTooLong() {
    let start = Date(timeIntervalSince1970: 0)
    var clock = AutosaveClock()
    #expect(clock.deadline == nil)
    clock.edited(isDirty: true, at: start)
    #expect(clock.deadline == start + 1)
    for second in stride(from: 0.5, through: 4.5, by: 0.5) { clock.edited(isDirty: true, at: start + second) }
    #expect(clock.deadline == start + 5)
    clock.saved(isDirty: true, at: start + 5.1)
    #expect(clock.deadline == start + 5.5)
    clock.failed(at: start + 5.6)
    #expect(clock.deadline == start + 10.6)
    clock.edited(isDirty: false, at: start + 6)
    #expect(clock.deadline == nil)
    #expect(AutosavePolicy().isDue(lastEdit: start, firstUnsaved: start, now: start + 1) && !AutosavePolicy().isDue(lastEdit: start, firstUnsaved: start, now: start + 0.9))
  }

  @Test func shouldKeepFoldsOnThisDevice() async throws {
    let desk = try TestDesk()
    let page = try await desk.addPage("Page", Sketch.branches("toggle one\n  p in\ntoggle two"))
    let folds = FoldStore(desk.workspace)
    #expect(try await folds.folded(on: page).isEmpty)
    #expect(try await folds.cleanUp() == 0)
    var editor = try await EditorSaver(desk.workspace).open(page)
    let pending = try await desk.workspace.store.pendingChanges(limit: .max).count
    try await folds.save([], on: page)
    #expect(try await !desk.workspace.store.read { try $0.database.tableExists(FoldStore.table) }, "nothing was folded")
    editor.setFolded(true, editor.id("one"))
    editor.setFolded(true, editor.id("two"))
    try await folds.save(editor.folded, on: page)
    #expect(try await EditorSaver(desk.workspace).open(page).folded == editor.folded)
    #expect(try await desk.workspace.store.pendingChanges(limit: .max).count == pending, "folds are not synced")
    let two = editor.id("two")
    try await desk.edit(page) { $0.remove(two) }
    #expect(try await folds.cleanUp() == 1)
    #expect(try await folds.folded(on: page) == [editor.id("one")])
    try await desk.workspace.write { _, transaction in try FoldStore.forget(page, in: transaction.database) }
    #expect(try await folds.folded(on: page).isEmpty)
  }
}

extension EditorState {
  /// The round trip of a screen, with a way to go on editing while the store writes.
  mutating func save(with saver: EditorSaver, meanwhile: (inout EditorState) -> Void = { _ in }) async throws {
    guard let commit = beginCommit() else { return }
    meanwhile(&self)
    do {
      committed(try await saver.save(commit))
    } catch {
      commitFailed()
      throw error
    }
  }

  var stored: StoredBlocks { StoredBlocks(base) }
}
