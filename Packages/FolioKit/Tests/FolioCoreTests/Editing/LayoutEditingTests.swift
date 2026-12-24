import Foundation
import ShadowTestSupport
import Testing

@testable import FolioCore

@Suite("Columns, dropping and the clipboard", TestTimeLimit.quick)
struct LayoutEditingTests {
  private static let columns = "p top\ncolumns\n  column\n    p a\n  column\n    p b\n  column\n    p c"

  @Test func shouldMakeAndExtendColumns() {
    var editor = EditorState(sketch: "p")
    editor.focusEnd()
    editor.insertColumns(2)
    #expect(editor.sketch == "columns\n  column\n    p\n  column\n    p")
    let row = editor.tree.roots[0]
    #expect(editor.selection == .caret(editor.tree.children(of: editor.tree.children(of: row)[0])[0], 0))
    editor.addColumn(toRow: row, at: 1)
    #expect(editor.tree.children(of: row).count == 3)
    #expect(ColumnShares.shares(of: row, in: editor.tree) == [334, 333, 333])
    for _ in 0..<10 { editor.addColumn(toRow: row) }
    #expect(editor.tree.children(of: row).count == EditorState.maximumColumns)
  }

  @Test func shouldKeepTheWordsOfARemovedColumn() {
    var editor = EditorState(sketch: Self.columns)
    let row = editor.tree.roots[1]
    let columns = editor.tree.children(of: row)
    editor.caret("b", 1)
    editor.removeColumn(columns[1])
    #expect(editor.sketch == "p top\ncolumns\n  column\n    p a\n    p b\n  column\n    p c")
    #expect(editor.selection == .caret(editor.id("b"), 1))
    editor.removeColumn(columns[0])
    #expect(editor.sketch == "p top\np a\np b\np c")
    var blank = EditorState(sketch: "columns\n  column\n    p\n  column\n    p b\n  column\n    p c")
    blank.focusEnd()
    blank.select(.caret(blank.id("p"), 0))
    blank.removeColumn(blank.tree.children(of: blank.tree.roots[0])[0])
    #expect(blank.selection == .caret(blank.id("b"), 0))
  }

  @Test func shouldShareTheWholeWidth() throws {
    var editor = EditorState(sketch: Self.columns)
    let row = editor.tree.roots[1]
    let columns = editor.tree.children(of: row)
    editor.moveDivider(after: columns[0], by: 100)
    #expect(ColumnShares.shares(of: row, in: editor.tree) == [434, 233, 333])
    editor.moveDivider(after: columns[1], by: -5000)
    #expect(ColumnShares.shares(of: row, in: editor.tree) == [434, 50, 516])
    #expect(editor.moveDivider(after: columns[2], by: 10) == nil)
    editor.addColumn(toRow: row, at: 0)
    let shares = ColumnShares.shares(of: row, in: editor.tree)
    #expect(shares.reduce(0, +) == 1000 && (240...250).contains(shares[0]))
    editor.delete([columns[0]])
    #expect(ColumnShares.shares(of: row, in: editor.tree).reduce(0, +) == 1000)
    try forAll { (generator: inout SeededGenerator) in
      let weights = (0..<Int.random(in: 1...25, using: &generator)).map { _ in Int.random(in: 0...1000, using: &generator) }
      let shares = ColumnShares.fitted(weights)
      #expect(shares.reduce(0, +) == 1000 && shares.allSatisfy { $0 >= min(50, 1000 / weights.count) })
    }
  }

  @Test(arguments: [
    (DropTarget.Edge.before, "p c\np a\nb b\n  p in"), (.after, "p a\np c\nb b\n  p in"), (.inside, "p a\n  p c\nb b\n  p in"),
    (.leading, "columns\n  column\n    p c\n  column\n    p a\nb b\n  p in"), (.trailing, "columns\n  column\n    p a\n  column\n    p c\nb b\n  p in"),
  ])
  func shouldDropABlock(_ edge: DropTarget.Edge, _ expected: String) {
    var editor = EditorState(sketch: "p a\nb b\n  p in\np c")
    let first = editor.tree
    #expect(editor.drop([editor.id("c")], on: DropTarget(editor.id("a"), edge)) != nil)
    #expect(editor.sketch == expected)
    editor.undo()
    #expect(editor.tree == first)
  }

  @Test func shouldDropBesideColumnsAndTidyUp() {
    var editor = EditorState(sketch: Self.columns)
    editor.drop([editor.id("a")], on: DropTarget(editor.id("b"), .trailing))
    #expect(editor.sketch == "p top\ncolumns\n  column\n    p b\n  column\n    p a\n  column\n    p c")
    editor.drop([editor.id("top")], on: DropTarget(editor.tree.roots[1], .leading))
    #expect(editor.sketch == "columns\n  column\n    p top\n  column\n    p b\n  column\n    p a\n  column\n    p c")
    editor.drop([editor.id("b"), editor.id("a"), editor.id("c")], on: DropTarget(editor.id("top"), .after))
    #expect(editor.sketch == "p top\np b\np a\np c")
  }

  @Test func shouldRefuseADropThatCannotBe() {
    let editor = EditorState(sketch: "b one\n  b two\ncode x\ntable a\n  row a=1")
    let (one, two) = (editor.id("one"), editor.id("two"))
    let table = editor.tree.roots[2]
    #expect(!editor.canDrop([one], on: DropTarget(two, .after)) && !editor.canDrop([one], on: DropTarget(one, .trailing)))
    #expect(!editor.canDrop([one], on: DropTarget(editor.id("x"), .inside)) && !editor.canDrop([one], on: DropTarget(table, .inside)))
    #expect(!editor.canDrop([one], on: DropTarget(editor.tree.children(of: table)[0], .leading)) && !editor.canDrop([], on: DropTarget(two, .after)))
    #expect(!editor.canDrop([one], on: DropTarget(.new(), .after)))
    #expect(editor.canDrop([two], on: DropTarget(one, .before)))
  }

  @Test func shouldFindTheTargetUnderThePointer() {
    var editor = EditorState(sketch: "b one\n  b two\ncolumns\n  column\n    p a\n  column\n    p b\n    p c\np last")
    let ids = Dictionary(uniqueKeysWithValues: ["one", "two", "a", "b", "c", "last"].map { ($0, editor.id($0)) })
    func frame(_ words: String, _ x: Double, _ y: Double, _ width: Double) -> BlockFrame { BlockFrame(id: editor.id(words), x: x, y: y, width: width, height: 20) }
    let frames = [
      frame("one", 100, 0, 400), frame("two", 124, 20, 376), frame("a", 100, 40, 190), frame("b", 310, 40, 190), frame("c", 310, 60, 190), frame("last", 100, 80, 400),
    ]
    func target(_ x: Double, _ y: Double, _ dragging: [BlockID] = []) -> DropTarget? { editor.dropTarget(x: x, y: y, frames: frames, dragging: dragging) }
    func expected(_ words: String, _ edge: DropTarget.Edge) -> DropTarget? { ids[words].map { DropTarget($0, edge) } }
    #expect(target(90, 5) == expected("one", .before))
    #expect(target(90, 15) == expected("one", .inside), "right above its first nested block")
    #expect(target(120, 35) == expected("two", .after))
    #expect(target(90, 35) == expected("one", .after), "left of the last nested block")
    #expect(target(200, 35) == expected("two", .inside))
    #expect(target(495, 5) == expected("one", .trailing))
    #expect(target(10, 85) == expected("last", .leading))
    #expect(target(305, 75) == expected("c", .after))
    #expect(target(110, 78) == expected("a", .after), "the shorter column's last block")
    #expect(target(90, 500) == expected("last", .after))
    #expect(target(90, 5, [ids["one"] ?? .new()]) == nil)
    editor.setFolded(true, ids["one"] ?? .new())
    #expect(editor.dropTarget(x: 90, y: 0, frames: []) == nil)
  }

  @Test func shouldCopyOutermostBlocksOnce() {
    let editor = EditorState(sketch: "b one\n  p in\ntable a\n  row a=1\n  row a=2\ncolumns\n  column\n    p x\n  column\n    p y")
    #expect(Sketch.text(editor.copy([editor.id("in"), editor.id("one")])) == "b one\n  p in")
    let rows = editor.tree.children(of: editor.tree.roots[1])
    #expect(Sketch.text(editor.copy(rows.reversed())) == "table a\n  row a=1\n  row a=2")
    #expect(Sketch.text(editor.copy(editor.tree.children(of: editor.tree.roots[2]))) == "p x\np y")
    #expect(editor.copySelection().isEmpty)
  }

  @Test func shouldCopyAndPasteAPartOfALine() {
    var editor = EditorState(sketch: "h1 one two\np abc")
    editor.select(.text(TextSelection(.text(editor.id("one two")), 0..<3)))
    let part = editor.copySelection()
    #expect(Sketch.text(part) == "p one")
    editor.select(.text(TextSelection(.text(editor.id("abc")), 1..<2)))
    editor.paste(part)
    #expect(editor.sketch == "h1 one two\np aonec")
    #expect(editor.selection == .caret(editor.id("aonec"), 4))
    editor.select(.text(TextSelection(.text(editor.id("one two")), 0..<7)))
    #expect(Sketch.text(editor.copySelection()) == "h1 one two")
  }

  @Test(arguments: [
    ("p", "h1 x", "h1 x"), ("b", "p x", "b x"), ("p ab", "h1 x", "p axb"), ("p ab", "p x\np y", "p ab\np x\np y"), ("p", "p x\n  b y\np z", "p x\n  b y\np z"),
    ("code ab", "p x\n  p y\nimage z", "code ax\\ny\\nzb"), ("p ab", "divider", "p ab\ndivider"), ("p ab", "code x", "p ab\ncode x"),
  ])
  func shouldPasteAtTheCaret(_ page: String, _ clipboard: String, _ expected: String) {
    var editor = EditorState(sketch: page)
    let copied = Sketch.branches(clipboard)
    let id = editor.tree.roots[0]
    editor.select(.caret(id, min(1, editor.tree[id]?.text.length ?? 0)))
    editor.paste(copied)
    #expect(editor.sketch == expected)
    #expect(!editor.tree.ordered.contains { id in copied.contains { $0.block.id == id } }, "pasted blocks have new ids")
    editor.undo()
    #expect(editor.sketch == page)
  }

  @Test func shouldPasteIntoCellsAndAfterSelectedBlocks() {
    var editor = EditorState(sketch: "table a b\n  row a=1 b=2\np end")
    let row = editor.tree.children(of: editor.tree.roots[0])[0]
    editor.select(.text(TextSelection(.cell(row, column: "a"), caret: 1)))
    editor.paste(Sketch.branches("p x\nb y"))
    #expect(editor.tree[row]?.attributes.cells["a"] == "1x\ny")
    editor.select(.text(TextSelection(.cell(row, column: "b"), caret: 0)))
    editor.paste(Sketch.branches("table q r\n  row q=7 r=8\n  row r=9"))
    #expect(editor.tree.table(editor.tree.roots[0])?.rows.count == 2 && editor.tree.table(editor.tree.roots[0])?.columns.count == 3)
    editor.select(.blocks([row]))
    editor.paste(Sketch.branches("p after"))
    #expect(editor.sketch.hasSuffix("\np after\np end"))
    editor.select(.none)
    editor.paste(Sketch.branches("p last"))
    #expect(editor.sketch.hasSuffix("p end\np last"))
  }

  @Test func shouldCutWhatIsSelected() {
    var editor = EditorState(sketch: "p one\nb two\n  p in")
    editor.select(.blocks([editor.id("two")]))
    let cut = editor.cutSelection()
    #expect(cut.map { Sketch.text($0.copied) } == "b two\n  p in" && editor.sketch == "p one")
    #expect(editor.cutSelection() == nil, "nothing is selected at a caret")
    #expect(editor.deleteSelection() == nil)
  }

  @Test func shouldDropBlocksFromElsewhere() {
    var editor = EditorState(sketch: "p a\np b")
    let branches = Sketch.branches("p x\np y")
    editor.drop(branches, on: DropTarget(editor.id("a"), .trailing))
    #expect(editor.sketch == "columns\n  column\n    p a\n  column\n    p x\n    p y\np b")
    editor.drop(branches, on: DropTarget(editor.id("b"), .before))
    #expect(editor.tree.count == 9)
  }
}
