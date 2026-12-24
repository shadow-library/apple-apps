import FolioCore
import Testing

@testable import Folio

@Suite("Block keys", TestTimeLimit.quick)
struct BlockKeysTests {
  private let one = BlockSketch.block(.paragraph, "One")
  private let line = BlockSketch.block(.divider)
  private let inner = BlockSketch.block(.paragraph, "Inner")
  private let three = BlockSketch.block(.paragraph, "Three")

  private func editor(selecting chosen: [BlockBranch]) -> (editor: EditorState, toggle: BlockID) {
    let toggle = BlockSketch.block(.toggle, "Toggle", [inner])
    var editor = BlockSketch.editor([one, line, toggle, three])
    editor.select(.blocks(chosen.map(\.block.id)))
    return (editor, toggle.block.id)
  }

  private func action(_ key: BlockKeyPress.Key, in editor: EditorState, extending: Bool = false, toEnd: Bool = false, cursor: BlockCursor? = nil) -> BlockKeyAction? {
    BlockKeys.action(for: BlockKeyPress(key: key, isExtending: extending, isToEnd: toEnd), in: editor, cursor: cursor, page: 2)
  }

  @Test func shouldLeaveEveryKeyToTheWindowWithoutSelectedBlocks() {
    var editor = editor(selecting: [one]).editor
    editor.select(.caret(one.block.id, 0))
    #expect(action(.down, in: editor) == nil)
    #expect(action(.delete, in: editor) == nil)
  }

  @Test func shouldGoFromBlockToBlock() {
    let (editor, toggle) = editor(selecting: [one])
    #expect(action(.down, in: editor) == .select(.blocks([line.block.id])))
    #expect(action(.up, in: editor) == nil)
    #expect(action(.pageDown, in: editor) == .select(.blocks([toggle])))
    #expect(action(.down, in: editor, toEnd: true) == .select(.blocks([three.block.id])))
    #expect(action(.end, in: editor) == .select(.blocks([three.block.id])))
  }

  @Test func shouldPutTheCaretIntoTheTextBesideALineAcrossThePage() {
    let (editor, toggle) = editor(selecting: [line])
    #expect(action(.up, in: editor) == .select(.caret(one.block.id, 3)))
    #expect(action(.down, in: editor) == .select(.caret(toggle, 0)))
  }

  @Test func shouldGrowTheSelectionAtTheEndThatMoves() {
    let (editor, toggle) = editor(selecting: [one, line])
    let down = BlockCursor(anchor: one.block.id, lead: line.block.id)
    #expect(action(.down, in: editor, extending: true, cursor: down) == .extend(from: one.block.id, to: toggle))
    #expect(action(.up, in: editor, extending: true, cursor: down) == .extend(from: one.block.id, to: one.block.id))
    let up = BlockCursor(anchor: line.block.id, lead: one.block.id)
    #expect(action(.up, in: editor, extending: true, cursor: up) == nil)
    #expect(action(.down, in: editor, extending: true, cursor: up) == .extend(from: line.block.id, to: line.block.id))
  }

  @Test func shouldStartAnewWhenTheSelectionWasMadeInAnotherWay() {
    let stale = BlockCursor(anchor: three.block.id, lead: three.block.id)
    #expect(BlockCursor(stale, in: [one.block.id, line.block.id]) == BlockCursor(anchor: one.block.id, lead: line.block.id))
    #expect(BlockCursor(stale, in: []) == nil)
  }

  @Test func shouldFoldAndUnfoldWithTheSideArrows() {
    var (editor, toggle) = editor(selecting: [three])
    editor.select(.blocks([toggle]))
    #expect(action(.left, in: editor) == .fold(toggle, true))
    editor.setFolded(true, toggle)
    #expect(action(.left, in: editor) == nil)
    #expect(action(.right, in: editor) == .fold(toggle, false))
    editor.setFolded(false, toggle)
    editor.select(.blocks([inner.block.id]))
    #expect(action(.left, in: editor) == .select(.blocks([toggle])))
  }

  @Test func shouldEnterATextAtItsEndAndOpenAnythingElse() {
    #expect(action(.enter, in: editor(selecting: [one]).editor) == .select(.caret(one.block.id, 3)))
    #expect(action(.enter, in: editor(selecting: [line]).editor) == .open(line.block.id))
  }

  @Test func shouldEnterATableAtItsFirstCell() throws {
    let table = BlockSketch.table(rows: 2, columns: 2)
    var editor = BlockSketch.editor([table])
    editor.select(.blocks([table.block.id]))
    let cell = TextPlace.cell(try #require(table.children.first?.block.id), column: "c0")
    #expect(action(.enter, in: editor) == .select(.text(TextSelection(cell, caret: 0))))
  }

  @Test func shouldShowOnlyAFileWithTheSpaceBar() {
    #expect(action(.space, in: editor(selecting: [line]).editor) == nil)
    var image = Block(.image)
    image.attributes.file = BlockFiles.picture()
    var editor = BlockSketch.editor([BlockBranch(image)])
    editor.select(.blocks([image.id]))
    #expect(action(.space, in: editor) == .open(image.id))
  }

  @Test func shouldDeleteIndentAndLetGo() {
    let editor = editor(selecting: [one]).editor
    #expect(action(.delete, in: editor) == .delete)
    #expect(action(.tab, in: editor) == .indent)
    #expect(action(.tab, in: editor, extending: true) == .outdent)
    #expect(action(.escape, in: editor) == .select(.none))
  }
}

@Suite("Block choice", TestTimeLimit.quick)
struct BlockChoiceTests {
  private let inner = BlockSketch.block(.paragraph, "Inner")
  private let after = BlockSketch.block(.paragraph, "After")

  @Test func shouldTakeBlocksInAndOut() {
    let holder = BlockSketch.block(.toggle, "Toggle", [inner])
    let tree = BlockSketch.editor([holder, after]).tree
    let (outer, nested, last) = (holder.block.id, inner.block.id, after.block.id)
    #expect(BlockChoice.toggled(last, in: [outer], tree) == [outer, last])
    #expect(BlockChoice.toggled(last, in: [outer, last], tree) == [outer])
    #expect(BlockChoice.toggled(outer, in: [nested, last], tree) == [last, outer])
    #expect(BlockChoice.toggled(nested, in: [outer, last], tree) == [last])
  }
}
