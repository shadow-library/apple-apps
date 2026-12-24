import Foundation
import Testing

@testable import FolioCore

@Suite("Editing structure", TestTimeLimit.quick)
struct StructureEditingTests {
  @Test func shouldIndentNeighboursTogether() {
    var editor = EditorState(sketch: "b one\n  b in\nb two\nb three\ndivider\np last")
    let (two, three) = (editor.id("two"), editor.id("three"))
    editor.select(.blocks([two, three]))
    #expect(editor.indent([three, two]) == .blocks([two, three]))
    #expect(editor.sketch == "b one\n  b in\n  b two\n  b three\ndivider\np last")
    #expect(editor.indent([editor.id("last")]) == nil, "a divider takes nothing in")
    #expect(editor.indent([editor.id("one")]) == nil)
    #expect(editor.indent([editor.id("in")]) == nil)
  }

  @Test func shouldOpenAClosedToggleItIndentsInto() {
    var editor = EditorState(sketch: "toggle one\n  p in\np two")
    editor.setFolded(true, editor.id("one"))
    editor.indent([editor.id("two")])
    #expect(editor.folded.isEmpty)
  }

  @Test(arguments: [
    ("b one\n  b two\n  b three", ["two"], "b one\nb two\n  b three"),
    ("b one\n  b two\n  b three\n  b four", ["two", "three"], "b one\nb two\nb three\n  b four"),
    ("b one\n  divider\n  b three", ["divider"], "b one\ndivider\nb three"),
    ("b one\n  b two\n    p in\n  b three", ["two"], "b one\nb two\n  p in\n  b three"),
    ("b one\n  b two\n    b three\n      b four", ["three", "four"], "b one\n  b two\n  b three\n    b four"),
    ("b a\n  b x\n  b y\n    b z", ["x", "z"], "b a\nb x\n  b y\n  b z"),
  ])
  func shouldOutdentWithoutChangingTheOrder(_ page: String, _ words: [String], _ expected: String) {
    var editor = EditorState(sketch: page)
    let order = editor.tree.ordered
    #expect(editor.outdent(words.map(editor.id)) != nil)
    #expect(editor.sketch == expected)
    #expect(editor.tree.ordered == order)
  }

  @Test func shouldNotOutdentOutOfAColumn() {
    var editor = EditorState(sketch: "columns\n  column\n    p a\n  column\n    p b")
    #expect(editor.outdent([editor.id("a")]) == nil)
    #expect(editor.outdent([editor.id("column")]) == nil)
  }

  @Test func shouldMoveBlocksUpAndDown() {
    var editor = EditorState(sketch: "b one\n  b in\nb two\nb three")
    let two = editor.id("two")
    editor.moveUp([two])
    #expect(editor.sketch == "b two\nb one\n  b in\nb three")
    #expect(editor.moveUp([two]) == nil)
    editor.moveDown([two])
    editor.moveDown([two])
    #expect(editor.sketch == "b one\n  b in\nb three\nb two")
    #expect(editor.moveDown([two]) == nil)
    editor.moveUp([editor.id("in")])
    #expect(editor.sketch == "b in\nb one\nb three\nb two")
  }

  @Test func shouldMoveOutOfColumnsAndDissolveThem() {
    var editor = EditorState(sketch: "p top\ncolumns\n  column\n    p a\n  column\n    p b\n    p c")
    editor.moveDown([editor.id("a")])
    #expect(editor.sketch == "p top\np b\np c\np a")
    editor.undo()
    editor.moveUp([editor.id("b")])
    #expect(editor.sketch == "p top\np b\ncolumns\n  column\n    p a\n  column\n    p c")
  }

  @Test func shouldRefuseToMoveABlockIntoItselfOrWhereItCannotBe() {
    var editor = EditorState(sketch: "b one\n  b two\ntable a\n  row a=1\ncode x")
    let (one, two) = (editor.id("one"), editor.id("two"))
    #expect(editor.move([one], to: BlockPosition(parent: two, index: 0)) == nil)
    #expect(editor.move([one], to: BlockPosition(parent: one, index: 0)) == nil)
    #expect(editor.move([one], to: BlockPosition(parent: editor.id("x"), index: 0)) == nil)
    #expect(editor.move([one], to: BlockPosition(parent: editor.tree.roots[1], index: 0)) == nil)
    #expect(editor.move([editor.tree.children(of: editor.tree.roots[1])[0]], to: BlockPosition(index: 0)) == nil)
    #expect(editor.move([one], to: BlockPosition(index: 1)) == nil, "it is there already")
    #expect(!editor.isDirty && !editor.canUndo)
  }

  @Test func shouldTurnLinesIntoOtherLines() {
    var editor = EditorState(sketch: "b one\n  p in\nlink\np two")
    let (one, two) = (editor.id("one"), editor.id("two"))
    editor.select(.text(TextSelection(.text(one), 0..<3)))
    editor.toggle(.bold)
    editor.turnInto(.heading1, toggleable: true, [one, editor.id("link"), two])
    #expect(editor.sketch == "fold1 one\n  p in\nlink\nfold1 two")
    editor.turnInto(.code, [one])
    #expect(editor.sketch == "code one\np in\nlink\nfold1 two")
    #expect(editor.tree[one]?.text == RichText("one"))
    #expect(editor.tree[one]?.id == one)
    #expect(editor.turnInto(.code, [editor.id("link")]) == nil)
    #expect(editor.turnInto(.divider, [two]) == nil)
    editor.undo()
    #expect(editor.tree[one]?.text.spans.first?.style.marks == .bold)
    editor.turnInto(.callout, [one])
    editor.turnInto(.quote, [one])
    #expect(editor.sketch.hasPrefix("quote one\n  p in"))
  }

  @Test func shouldDeleteWithWhatIsNestedAndFocusNearby() {
    var editor = EditorState(sketch: "p one\nb two\n  b in\np three")
    #expect(editor.delete([editor.id("in"), editor.id("two")]) == .caret(editor.id("one"), 3))
    #expect(editor.sketch == "p one\np three")
    #expect(editor.delete([editor.id("one")]) == .caret(editor.id("three"), 0))
    #expect(editor.delete([editor.id("three")]) == EditorSelection.none)
    #expect(editor.tree.isEmpty)
    #expect(editor.delete([.new()]) == nil)
    editor.undo()
    editor.undo()
    editor.undo()
    #expect(editor.sketch == "p one\nb two\n  b in\np three")
  }

  @Test func shouldDissolveColumnsWhenOneIsLeft() {
    var editor = EditorState(sketch: "columns\n  column\n    p a\n  column\n    p b\n  column\n    p c")
    editor.delete([editor.id("a")])
    #expect(editor.sketch == "columns\n  column\n    p b\n  column\n    p c")
    editor.delete([editor.id("c")])
    #expect(editor.sketch == "p b")
  }

  @Test func shouldDuplicateWithNewIDsAndLinksInsideTheCopy() throws {
    var editor = EditorState(sketch: "b one\n  p in\np two")
    let (one, inner) = (editor.id("one"), editor.id("in"))
    editor.caret("one", 3)
    editor.insertMention(.block(editor.page, inner), label: "See")
    editor.duplicate([one, inner])
    let selection = editor.selection
    #expect(editor.sketch == "b oneSee\n  p in\nb oneSee\n  p in\np two")
    let copy = try #require(selection.blockIDs.first)
    #expect(selection == .blocks([copy]) && copy != one)
    let copied = try #require(editor.tree.children(of: copy).first)
    #expect(editor.tree[copy]?.text.targets == [.block(editor.page, copied)])
    #expect(Set(editor.tree.ordered).count == 5)
  }

  @Test func shouldTakeOverAPageChangedAsAWholeInOneStep() {
    var editor = EditorState(sketch: "p one cat\np two cats")
    editor.caret("one cat", 7)
    var edited = editor.tree
    for id in edited.roots { edited.update(id) { $0.text = RichText($0.text.plain.replacingOccurrences(of: "cat", with: "ox")) } }
    #expect(editor.apply(edited) == .caret(editor.tree.roots[0], 6))
    #expect(editor.sketch == "p one ox\np two oxs")
    editor.undo()
    #expect(editor.sketch == "p one cat\np two cats" && !editor.canUndo)
    #expect(editor.apply(BlockTree(.new())) == nil, "another page is refused")
  }

  @Test func shouldSetColorsAndChecks() {
    var editor = EditorState(sketch: "todo one\ndone two\np three")
    let ids = editor.tree.roots
    editor.setColor(.blue, of: ids)
    #expect(ids.allSatisfy { editor.tree[$0]?.attributes.color == .blue })
    editor.toggleCheck(ids)
    #expect(editor.sketch == "done one\ndone two\np three")
    editor.toggleCheck(ids)
    #expect(editor.sketch == "todo one\ntodo two\np three")
    #expect(editor.toggleCheck([ids[2]]) == nil)
  }

  @Test func shouldInsertBlocksWhereTheyCanStand() {
    var editor = EditorState(sketch: "p one")
    let loose = Sketch.branches("column\n  p a\nrow x=1 y=2\nrow y=3\ncolumns\n  column\n    p b\n  p c\ncode d\n  p e")
    editor.insert(loose, after: editor.id("one"))
    #expect(editor.sketch == "p one\np a\ntable x y\n  row x=1 y=2\n  row y=3\ncolumns\n  column\n    p b\n  column\n    p c\ncode d\np e")
    let taken = editor.tree.branches
    editor.insert(taken, before: editor.id("one"))
    #expect(Set(editor.tree.ordered).count == editor.tree.count)
    #expect(editor.tree.roots.count == 12)
    #expect(editor.insert([], after: editor.id("one")) == nil)
    var other = EditorState(sketch: "p one")
    other.insert(Sketch.branches("columns\n  columns\n  column\n    p a"), after: other.id("one"))
    #expect(other.sketch == "p one\np a", "nothing is made of a row without columns")
  }

  @Test func shouldTurnAnEmptyLineIntoABlockOrPutItAfter() {
    var editor = EditorState(sketch: "p\np next")
    let first = editor.tree.roots[0]
    #expect(editor.insertBlock(BlockBranch(Block(.divider)), at: first) == .caret(editor.id("next"), 0))
    #expect(editor.sketch == "divider\np next" && editor.tree.roots[0] == first)
    editor.caret("next")
    editor.insertBlock(BlockBranch(Block(.divider)))
    #expect(editor.sketch == "divider\np next\ndivider\np")
    #expect(editor.selection == .caret(editor.tree.roots[3], 0))
    #expect(editor.insertBlock(BlockBranch(Block(.image)), at: first) == .caret(editor.id("next"), 0))
  }

  @Test func shouldKeepNewerBlocksAsTheyAre() {
    let page = PageID.new()
    let strange = Block(id: .new(), type: .unknown("hologram"), text: "words", attributes: BlockAttributes(), isChecked: false)
    let (first, last) = (Block(.paragraph, "one"), Block(.paragraph, "two"))
    var editor = EditorState(BlockTree(page, [BlockBranch(first), BlockBranch(strange, [BlockBranch(Block(.paragraph, "in"))]), BlockBranch(last)]))
    #expect(editor.mergeBackward(last.id) == .caret(editor.id("intwo"), 2))
    #expect(editor.turnInto(.paragraph, [strange.id]) == nil)
    #expect(editor.indent([first.id]) == nil)
    #expect(editor.setText("changed", of: .text(strange.id), selection: 0..<0, at: .distantPast) == nil)
    #expect(editor.tree[strange.id] == strange)
    editor.splitBlock(strange.id, at: 0)
    #expect(editor.tree.count >= 4)
  }
}
