import Foundation
import ShadowCore
import Testing

@testable import FolioCore

@Suite("Merging edits", TestTimeLimit.standard)
struct MergeTests {
  private static let page = PageID.new()

  private static func record(_ words: String, parent: BlockID? = nil, rank: Rank) -> BlockRecord {
    BlockRecord(
      id: .new(), place: BlockPlace(page: page, parent: parent, rank: rank), type: .known(.paragraph), text: BlockText(RichText(words), version: TextVersion()),
      attributes: BlockAttributes(), isChecked: false)
  }

  /// Two blocks in order and, before them by its rank, one whose parent is gone, which is shown last.
  private static func damaged() throws -> (tree: BlockTree, ids: [BlockID]) {
    let ranks = try #require(Rank.between(nil, nil, count: 3))
    let records = [record("one", rank: ranks[1]), record("two", rank: ranks[2]), record("stray", parent: .new(), rank: ranks[0])]
    return (BlockTree(records: records, of: page), records.map(\.id))
  }

  @Test func shouldKeepShowingAStrayBlockLastAfterEveryMerge() throws {
    let (stored, ids) = try Self.damaged()
    #expect(stored.roots == ids)
    var editor = EditorState(stored)
    editor.caret("one", 3)
    editor.type("!")
    #expect(editor.tree.roots == ids)
    editor.rebase(onto: StoredBlocks(stored))
    #expect(editor.tree.roots == ids && editor.dirtyBlocks == [ids[0]])
    editor.undo()
    #expect(editor.tree.roots == ids && editor.tree == stored)
  }

  @Test func shouldKeepWhatIsPutAfterAStrayBlockThereWhenItIsRead() async throws {
    let (stored, ids) = try Self.damaged()
    var editor = EditorState(stored)
    editor.addLine(after: ids[2])
    let added = try #require(editor.tree.roots.last)
    #expect(editor.tree.roots == ids + [added])
    let records = editor.tree.placed.values.map { placed in
      BlockRecord(
        id: placed.block.id, place: BlockPlace(page: Self.page, parent: placed.parent, rank: placed.rank), type: placed.block.type,
        text: BlockText(placed.block.text, version: TextVersion()), attributes: placed.block.attributes, isChecked: false)
    }
    #expect(BlockTree(records: records, of: Self.page).roots == ids + [added])
    editor.undo()
    #expect(editor.tree.roots == ids && !editor.isDirty)
  }

  /// A block alone on a page has the first rank, which the place it is given instead must not have again, or nothing would be written.
  @Test func shouldGiveAStrayBlockAPlaceThatDiffersFromItsOwn() throws {
    let records = [Self.record("one", parent: .new(), rank: .first), Self.record("two", parent: .new(), rank: .first)].sorted { $0.id < $1.id }
    var editor = EditorState(BlockTree(records: records, of: Self.page))
    let (first, second) = (editor.tree.roots[0], editor.tree.roots[1])
    editor.move([second], to: BlockPosition(index: 0))
    #expect(editor.tree.roots == [second, first] && editor.dirtyBlocks == [second])
    editor.addLine(after: first)
    #expect(editor.dirtyBlocks.count == 3 && editor.tree.roots.firstIndex(of: first) == 1)
    editor.undo()
    editor.undo()
    #expect(editor.tree.roots == [first, second] && !editor.isDirty)
  }

  @Test func shouldMergeAttributesOneByOne() {
    var old = BlockAttributes()
    old.color = .red
    old.cells = ["a": "1", "b": "2"]
    var (mine, theirs) = (old, old)
    mine.color = nil
    mine.cells["a"] = "mine"
    theirs.isToggleable = true
    theirs.cells["b"] = "theirs"
    let merged = BlockAttributes.merged(old, mine, over: theirs)
    #expect(merged.color == nil && merged.isToggleable && merged.cells == ["a": "mine", "b": "theirs"])
    let undone = BlockAttributes.merged(mine, old, over: merged) { $0 == $1 }
    #expect(undone.color == .red && undone.isToggleable && undone.cells == ["a": "1", "b": "theirs"])
    var again = merged
    again.color = .blue
    #expect(BlockAttributes.merged(mine, old, over: again) { $0 == $1 }.color == .blue, "a color changed since is not taken back")
  }

  @Test func shouldWriteOnlyTheAttributesThatWereEdited() async throws {
    let desk = try TestDesk()
    let page = try await desk.addPage("Page", Sketch.branches("table a b\n  row a=1 b=2"))
    let saver = EditorSaver(desk.workspace)
    var (first, second) = (try await saver.open(page), try await saver.open(page))
    let table = first.tree.roots[0]
    let row = first.tree.children(of: table)[0]
    first.select(.text(TextSelection(.cell(row, column: "a"), caret: 1)))
    first.type("!")
    first.setColor(.blue, of: [table])
    second.select(.text(TextSelection(.cell(row, column: "b"), caret: 1)))
    second.type("?")
    second.setHeader(row: true, of: table)
    try await first.save(with: saver)
    try await second.save(with: saver)
    let stored = try await desk.blocks(of: page)
    #expect(stored[row]?.attributes.cells == ["a": "1!", "b": "2?"])
    #expect(stored[table]?.attributes.color == .blue && stored[table]?.attributes.hasHeaderRow == true)
    first.rebase(onto: try await saver.reading(page))
    second.rebase(onto: try await saver.reading(page))
    #expect(first.tree == stored && second.tree == stored)
    first.undo()
    first.undo()
    #expect(first.sketch == "table a b\n  row a=1 b=2?" && first.tree[table]?.attributes.hasHeaderRow == true)
  }

  @Test func shouldKeepATextWrittenOverWithoutBeingSeen() async throws {
    let (desk, other) = (try TestDesk(), try TestDesk(seed: 2))
    let page = try await desk.addPage("Page", Sketch.branches("p start\np next"))
    try await desk.send(to: other)
    let (mine, theirs) = (EditorSaver(desk.workspace), EditorSaver(other.workspace))
    var (first, second) = (try await mine.open(page), try await theirs.open(page))
    second.caret("start", 5)
    second.type(" theirs")
    try await second.save(with: theirs)
    first.caret("start", 5)
    first.type(" mine")
    try await other.send(to: desk)
    first.rebase(onto: try await mine.reading(page))
    #expect(first.sketch == "p start mine\np next", "what is being written stays on the screen")
    try await first.save(with: mine)
    let conflicts = try await desk.workspace.read { try $0.conflicts(on: page) }
    #expect(conflicts.map(\.text.plain) == ["start theirs"])
    first.type("!")
    try await first.save(with: mine)
    #expect(try await desk.workspace.read { try $0.conflicts(on: page) }.count == 1)
  }

  @Test func shouldBringBackABlockThatWasRemovedElsewhereWhileItWasEdited() async throws {
    let (desk, other) = (try TestDesk(), try TestDesk(seed: 2))
    let page = try await desk.addPage("Page", Sketch.branches("p one\np two\np three"))
    try await desk.send(to: other)
    let (mine, theirs) = (EditorSaver(desk.workspace), EditorSaver(other.workspace))
    var (first, second) = (try await mine.open(page), try await theirs.open(page))
    second.delete([second.id("two"), second.id("three")])
    try await second.save(with: theirs)
    first.caret("two", 3)
    first.type("!")
    try await other.send(to: desk)
    first.rebase(onto: try await mine.reading(page))
    #expect(first.sketch == "p one\np two!")
    try await first.save(with: mine)
    try await desk.send(to: other)
    second.rebase(onto: try await theirs.reading(page))
    #expect(second.sketch == "p one\np two!")
    second.undo()
    #expect(second.sketch == "p one\np two!\np three", "undoing brings back only what is still gone")
  }
}
