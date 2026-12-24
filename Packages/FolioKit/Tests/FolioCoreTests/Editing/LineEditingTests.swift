import Foundation
import Testing

@testable import FolioCore

@Suite("Editing lines", TestTimeLimit.quick)
struct LineEditingTests {
  @Test(arguments: [
    ("b one", "one", 2, "b on\nb e"),
    ("todo one", "one", 3, "todo one\ntodo"),
    ("done one", "one", 1, "done o\ntodo ne"),
    ("h1 one", "one", 3, "h1 one\np"),
    ("h1 one", "one", 1, "h1 o\np ne"),
    ("quote one", "one", 3, "quote one\np"),
    ("p one", "one", 0, "p\np one"),
    ("h2 one\n  p in", "one", 0, "p\nh2 one\n  p in"),
    ("n one\n  p in", "one", 1, "n o\n  p in\nn ne"),
    ("toggle one\n  p in", "one", 3, "toggle one\n  p\n  p in"),
    ("fold2 one", "one", 3, "fold2 one\n  p"),
    ("code one", "one", 1, "code o\\nne"),
    ("p ```swift", "```swift", 8, "code"),
    ("divider\np after", "divider", 0, "divider\np\np after"),
  ])
  func shouldSplitALine(_ page: String, _ words: String, _ offset: Int, _ expected: String) {
    var editor = EditorState(sketch: page)
    let first = editor.sketch
    #expect(editor.splitBlock(editor.id(words), at: offset) != nil)
    #expect(editor.sketch == expected)
    editor.undo()
    #expect(editor.sketch == first)
  }

  @Test func shouldKeepTheIDWithTheTextWhenALineIsSplitAtItsStart() {
    var editor = EditorState(sketch: "b one")
    let id = editor.id("one")
    #expect(editor.splitBlock(id, at: 0) == .caret(id, 0))
    #expect(editor.tree[id]?.text == "one")
    #expect(editor.splitBlock(id, at: 3)?.caret(in: id) == nil)
    #expect(editor.tree.roots.count == 3)
  }

  @Test func shouldReplaceTheSelectionWhenALineIsSplit() {
    var editor = EditorState(sketch: "p abcdef")
    #expect(editor.splitBlock(editor.id("abcdef"), at: 2..<4) != nil)
    #expect(editor.sketch == "p ab\np ef")
    editor.undo()
    #expect(editor.splitBlock(editor.id("abcdef"), at: 0..<6) != nil)
    #expect(editor.sketch == "p\np")
  }

  @Test func shouldLeaveAListFromAnEmptyItem() {
    var editor = EditorState(sketch: "b one\n  b\n  b two")
    let id = editor.id("b")
    editor.splitBlock(id, at: 0)
    #expect(editor.sketch == "b one\nb\n  b two")
    editor.splitBlock(id, at: 0)
    #expect(editor.sketch == "b one\np\n  b two")
    #expect(editor.selection == .caret(id, 0))
  }

  @Test func shouldStartANewLineAfterAClosedToggle() {
    var editor = EditorState(sketch: "toggle one\n  p in")
    editor.setFolded(true, editor.id("one"))
    editor.splitBlock(editor.id("one"), at: 3)
    #expect(editor.sketch == "toggle one\n  p in\np")
    #expect(editor.folded == [editor.id("one")])
  }

  @Test func shouldBreakALineWithinABlock() {
    var editor = EditorState(sketch: "p one")
    let id = editor.id("one")
    #expect(editor.insertLineBreak(in: .text(id), replacing: 1..<2) == .caret(id, 2))
    #expect(editor.sketch == "p o\\ne")
  }

  @Test(arguments: [
    ("h1 one", "one", "p one", 0),
    ("b one\n  p two", "two", "b one\np two", 0),
    ("p one\np two", "two", "p onetwo", 3),
    ("b one\n  b deep\np two", "two", "b one\n  b deeptwo", 4),
    ("p one\np two\n  p in", "two", "p onetwo\n  p in", 3),
    ("b one\n  b deep\np two\n  p in", "two", "b one\n  b deeptwo\n  p in", 4),
    ("code one\np two\n  p in", "two", "code onetwo\np in", 3),
    ("b one\n  p two\n  p three", "two", "b one\np two\n  p three", 0),
  ])
  func shouldJoinALineWithTheOneAbove(_ page: String, _ words: String, _ expected: String, _ caret: Int) {
    var editor = EditorState(sketch: page)
    let first = editor.sketch
    let landed = editor.mergeBackward(editor.id(words))
    #expect(editor.sketch == expected)
    guard case .text(let current)? = landed else {
      Issue.record("There is no caret")
      return
    }
    #expect(current.range == caret..<caret)
    editor.undo()
    #expect(editor.sketch == first)
  }

  @Test func shouldTakeAnEmptyLineAwayAndKeepTheTextsID() {
    var editor = EditorState(sketch: "p\np two")
    let id = editor.id("two")
    #expect(editor.mergeBackward(id) == .caret(id, 0))
    #expect(editor.tree.roots == [id])
  }

  @Test func shouldSelectABlockWithoutTextBeforeRemovingIt() {
    var editor = EditorState(sketch: "p one\ndivider\np two")
    let (divider, line) = (editor.id("divider"), editor.id("two"))
    #expect(editor.mergeBackward(line) == .blocks([divider]))
    #expect(!editor.canUndo)
    #expect(editor.delete([divider]) == .caret(line, 0))
    #expect(editor.sketch == "p one\np two")
    editor.undo()
    #expect(editor.selection == .blocks([divider]))
  }

  @Test func shouldNotJoinAcrossColumnsOrIntoAClosedToggle() {
    var editor = EditorState(sketch: "columns\n  column\n    p a\n  column\n    p b\np c\ntoggle t\n  p hidden\np d\n  p in")
    #expect(editor.mergeBackward(editor.id("b")) == nil)
    #expect(editor.mergeForward(editor.id("b")) == nil)
    #expect(editor.mergeBackward(editor.id("c")) == .blocks([editor.id("columns")]))
    editor.setFolded(true, editor.id("t"))
    editor.mergeBackward(editor.id("d"))
    #expect(editor.sketch == "columns\n  column\n    p a\n  column\n    p b\np c\ntoggle td\n  p hidden\np in")
  }

  @Test func shouldDoNothingAtTheEndsOfThePage() {
    var editor = EditorState(sketch: "p one")
    #expect(editor.mergeBackward(editor.id("one")) == nil)
    #expect(editor.mergeForward(editor.id("one")) == nil)
    #expect(!editor.isDirty)
  }

  @Test(arguments: [
    ("p one\nh1 two", "one", "p onetwo"),
    ("b one\n  b two\n    b deep\n  b three", "one", "b onetwo\n  b deep\n  b three"),
    ("b one\n  b two\np three\n  p in", "two", "b one\n  b twothree\n  p in"),
    ("p one\np two\n  p in", "one", "p onetwo\n  p in"),
    ("code one\np two", "one", "code onetwo"),
  ])
  func shouldPullUpTheLineBelow(_ page: String, _ words: String, _ expected: String) {
    var editor = EditorState(sketch: page)
    let first = editor.tree
    let id = editor.id(words)
    #expect(editor.mergeForward(id) == .caret(id, words.utf16.count))
    #expect(editor.sketch == expected)
    editor.undo()
    #expect(editor.tree == first)
  }

  @Test func shouldKeepTheLineBelowWhenTheCaretIsInAnEmptyOne() {
    var editor = EditorState(sketch: "p\nh1 two")
    let id = editor.id("two")
    #expect(editor.mergeForward(editor.id("p")) == .caret(id, 0))
    #expect(editor.sketch == "h1 two")
  }

  @Test func shouldStartWritingBelowThePage() {
    var editor = EditorState(BlockTree(.new()))
    #expect(editor.focusEnd() != nil)
    #expect(editor.sketch == "p")
    editor.focusEnd()
    #expect(editor.sketch == "p")
    editor.type("words")
    editor.focusEnd()
    #expect(editor.sketch == "p words\np")
  }

  @Test func shouldLeaveATableByALineAfterIt() {
    var editor = EditorState(sketch: "table a\n  row a=1\np end")
    editor.addLine(after: editor.id("row"))
    #expect(editor.sketch == "table a\n  row a=1\np\np end")
  }
}
