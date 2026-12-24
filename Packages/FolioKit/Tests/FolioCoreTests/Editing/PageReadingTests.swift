import Foundation
import Testing

@testable import FolioCore

@Suite("Order, outline and statistics", TestTimeLimit.quick)
struct PageReadingTests {
  @Test func shouldNumberListsByDepth() {
    let editor = EditorState(sketch: "n a\nn b\n  n c\n  n d\n    n e\n    b x\n      n f\n    n g\np y\nn h")
    let numbers = Dictionary(uniqueKeysWithValues: editor.rows.map { (editor.tree[$0.id]?.text.plain ?? "", $0.number) })
    #expect(numbers == ["a": "1", "b": "2", "c": "a", "d": "b", "e": "i", "x": nil, "f": "i", "g": "i", "y": nil, "h": "1"])
    #expect(editor.rows.map(\.depth) == [0, 0, 1, 1, 2, 2, 3, 2, 0, 0])
  }

  @Test(arguments: [(1, "a", "i"), (26, "z", "xxvi"), (27, "aa", "xxvii"), (703, "aaa", "dcciii"), (4000, "ewv", "4000")])
  func shouldWriteLettersAndRomanNumbers(_ ordinal: Int, _ letters: String, _ roman: String) {
    #expect(ListNumber.text(ordinal, depth: 1) == letters)
    #expect(ListNumber.text(ordinal, depth: 2) == roman)
    #expect(ListNumber.text(ordinal, depth: 3) == String(ordinal))
  }

  @Test func shouldHideWhatIsFolded() {
    var editor = EditorState(sketch: "toggle one\n  p in\nb two\n  p deep\ncolumns\n  column\n    p a\n  column\n    p b\ntable c\n  row c=1")
    let (one, deep) = (editor.id("one"), editor.id("deep"))
    editor.setFolded(true, one)
    editor.setFolded(true, editor.id("two"))
    #expect(editor.folded == [one], "only toggles fold")
    #expect(editor.rows.count == 5 && editor.rows[0].isFolded)
    #expect(editor.block(below: one) == editor.id("two") && editor.block(above: editor.id("two")) == one)
    #expect(editor.focus(above: editor.id("two")) == .caret(one, 3))
    #expect(editor.block(above: one) == nil && editor.firstBlock == one)
    #expect(editor.block(below: deep) == editor.id("a") && editor.focus(below: editor.id("b")) == .blocks([editor.tree.roots[3]]))
    #expect(editor.lastBlock == editor.tree.roots[3] && editor.focus(below: editor.tree.roots[3]) == nil)
    #expect(editor.tree.rows(in: editor.tree.children(of: editor.tree.roots[2])[0]).map(\.id) == [editor.id("a")])
    editor.selectBlocks(from: editor.id("a"), to: one)
    #expect(editor.selection == .blocks([one, editor.id("two"), deep, editor.id("a")]))
    editor.setFolded(false, one)
    editor.select(.caret(editor.id("in"), 1))
    editor.setFolded(true, one)
    #expect(editor.selection == .caret(one, 3), "the caret leaves what is hidden")
    editor.select(.caret(editor.id("in"), 1))
    #expect(editor.folded.isEmpty, "a caret inside opens the toggle")
  }

  @Test func shouldSelectAllOfATextAndThenThePage() {
    var editor = EditorState(sketch: "p one\np two")
    editor.caret("one", 1)
    #expect(editor.selectAll() == .text(TextSelection(.text(editor.id("one")), 0..<3)))
    #expect(editor.selectAll() == .blocks(editor.tree.roots))
    var empty = EditorState(BlockTree(.new()))
    #expect(empty.selectAll() == nil)
  }

  @Test func shouldShowStrayColumnsAsTheirBlocks() {
    let page = PageID.new()
    let (column, inner) = (Block(.column), Block(.paragraph, "in"))
    let tree = BlockTree(page, [BlockBranch(column, [BlockBranch(inner)])])
    #expect(tree.rows().map(\.id) == [inner.id] && tree.shown() == [inner.id])
  }

  @Test func shouldShowARowThatLostItsTableAsATable() {
    var row = Block(.tableRow)
    row.attributes.cells = ["b": "two", "a": "one"]
    var editor = EditorState(BlockTree(.new(), [BlockBranch(Block(.paragraph, "p")), BlockBranch(row)]))
    #expect(editor.rows.count == 2 && editor.tree.shown().count == 2)
    #expect(editor.tree.table(row.id) == TableGrid(table: row.id, columns: [TableColumn(id: "a"), TableColumn(id: "b")], rows: [row.id]))
    editor.select(.text(TextSelection(.cell(row.id, column: "a"), caret: 3)))
    editor.type("!")
    #expect(editor.moveToCell(.next) == .text(TextSelection(.cell(row.id, column: "b"), caret: 3)))
    #expect(editor.moveToCell(.next) == nil && editor.addRow(to: row.id) == nil && editor.addColumn(to: row.id) == nil)
    let copied = editor.copy([row.id])
    editor.select(.caret(editor.id("p"), 1))
    editor.paste(copied)
    #expect(editor.sketch == "p p\ntable a b\n  row a=one! b=two\nrow a=one! b=two")
    editor.removeRow(row.id)
    #expect(editor.tree.roots.count == 2)
  }

  @Test func shouldShowBlocksThatAMergeLeftInATableOrBetweenColumns() {
    let (loose, second, inner) = (Block(.paragraph, "loose"), Block(.paragraph, "second"), Block(.paragraph, "in"))
    let table = BlockBranch(Block(.table), [BlockBranch(loose), BlockBranch(Block(.tableRow))])
    let row = BlockBranch(Block(.columns), [BlockBranch(second), BlockBranch(Block(.column), [BlockBranch(inner)])])
    var editor = EditorState(BlockTree(.new(), [table, row]))
    #expect(editor.rows.map(\.id) == [table.block.id, loose.id, row.block.id, second.id])
    #expect(editor.rows.map(\.depth) == [0, 1, 0, 1])
    #expect(editor.tree.shown() == [table.block.id, loose.id, inner.id, second.id])
    #expect(editor.tree.columns(of: row.block.id).count == 1 && ColumnShares.shares(of: row.block.id, in: editor.tree) == [1000])
    editor.removeRow(table.children[1].block.id)
    #expect(editor.tree.roots == [loose.id, row.block.id], "it is not taken away with the table")
  }

  @Test func shouldOutlineThePage() {
    let editor = EditorState(sketch: "h2 Before\nh1 One\np text\nh3 Deep  title\nfold2 Two\n  h3 Inside\nh1\nh1 Three")
    let outline = PageOutline(of: editor.tree)
    #expect(outline.entries.map(\.title) == ["Before", "One", "Deep title", "Two", "Inside", "Three"])
    #expect(outline.entries.map(\.level) == [2, 1, 3, 2, 3, 1])
    #expect(outline.entries.map(\.depth) == [0, 0, 1, 1, 2, 0])
  }

  @Test(arguments: [
    ("", 0, 0, 0), ("One two", 2, 7, 6), ("It\u{2019}s well-known, isn't it?", 4, 26, 23), ("3.14 and 2", 3, 10, 8), ("\u{4F60}\u{597D} world", 3, 8, 7), ("a - b", 2, 5, 3),
    ("one\ntwo", 2, 6, 6),
    ("\u{1F680} go", 1, 4, 3), ("\u{3053}\u{3093}", 2, 2, 2),
  ])
  func shouldCountWords(_ text: String, _ words: Int, _ characters: Int, _ withoutSpaces: Int) {
    let statistics = PageStatistics(of: RichText(text))
    #expect(statistics.words == words && statistics.characters == characters && statistics.charactersWithoutSpaces == withoutSpaces)
  }

  @Test func shouldCountAPageWithItsCellsAndCaptions() {
    let editor = EditorState(sketch: "p one two\nimage A picture\ntable a b\n  row a=1 b=2\ncolumns\n  column\n    p x\n  column\n    p y")
    let statistics = PageStatistics(of: editor.tree)
    #expect(statistics.blocks == 5 && statistics.words == 8)
    #expect(statistics.readingMinutes == 1 && PageStatistics(of: "").readingMinutes == 0)
    #expect(PageStatistics(of: RichText(String(repeating: "word ", count: 460))).readingMinutes == 2)
    #expect(PageStatistics(of: editor.tree, [editor.id("one two")]).words == 2)
  }
}
