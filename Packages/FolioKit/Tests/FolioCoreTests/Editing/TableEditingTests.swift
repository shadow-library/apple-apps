import Foundation
import Testing

@testable import FolioCore

@Suite("Editing tables", TestTimeLimit.quick)
struct TableEditingTests {
  private static let page = "p top\ntable a b\n  row a=1 b=2\n  row a=3 b=4"

  private static func editor() -> (editor: EditorState, table: BlockID, rows: [BlockID]) {
    let editor = EditorState(sketch: page)
    let table = editor.tree.roots[1]
    return (editor, table, editor.tree.children(of: table))
  }

  @Test func shouldMakeATableAndTypeInIt() throws {
    var editor = EditorState(sketch: "p")
    editor.focusEnd()
    editor.insertTable(rows: 2, columns: 3)
    let grid = try #require(editor.tree.table(editor.tree.roots[0]))
    #expect(grid.rows.count == 2 && grid.columns.count == 3 && editor.tree[grid.table]?.attributes.hasHeaderRow == true)
    editor.type("hi")
    editor.moveToCell(.next)
    editor.type("there")
    #expect(editor.tree[grid.rows[0]]?.attributes.cells == [grid.columns[0].id: "hi", grid.columns[1].id: "there"])
    editor.undo()
    editor.undo()
    editor.undo()
    #expect(editor.sketch == "p")
  }

  @Test func shouldMoveThroughCellsAndAddARowAtTheEnd() {
    var (editor, table, rows) = Self.editor()
    editor.select(.text(TextSelection(.cell(rows[0], column: "b"), caret: 0)))
    #expect(editor.moveToCell(.above) == nil)
    #expect(editor.moveToCell(.next) == .text(TextSelection(.cell(rows[1], column: "a"), caret: 1)))
    #expect(editor.moveToCell(.previous) == .text(TextSelection(.cell(rows[0], column: "b"), caret: 1)))
    #expect(editor.moveToCell(.below) == .text(TextSelection(.cell(rows[1], column: "b"), caret: 1)))
    #expect(editor.moveToCell(.below) == nil)
    editor.moveToCell(.next)
    #expect(editor.tree.children(of: table).count == 3)
    #expect(editor.selection == .text(TextSelection(.cell(editor.tree.children(of: table)[2], column: "a"), caret: 0)))
  }

  @Test func shouldAddMoveAndRemoveRowsAndColumns() throws {
    var (editor, table, rows) = Self.editor()
    let first = editor.tree
    editor.addRow(to: table, at: 1)
    #expect(editor.tree.children(of: table).firstIndex(of: rows[1]) == 2)
    editor.moveRow(rows[1], to: 0)
    #expect(editor.tree.children(of: table).first == rows[1])
    editor.addColumn(to: table, at: 0)
    #expect(try #require(editor.tree.table(table)).columns.map(\.id).dropFirst() == ["a", "b"])
    editor.moveColumn("b", of: table, to: 1)
    #expect(try #require(editor.tree.table(table)).columns.map(\.id).dropFirst() == ["b", "a"])
    editor.removeColumn("b", of: table)
    #expect(editor.tree[rows[0]]?.attributes.cells == ["a": "1"])
    editor.setWidth(10, ofColumn: "a", of: table)
    #expect(editor.tree.table(table)?.columns.last == TableColumn(id: "a", width: 40))
    editor.setHeader(row: true, column: true, of: table)
    #expect(editor.tree[table]?.attributes.hasHeaderColumn == true)
    editor.removeRow(rows[0])
    #expect(editor.tree.children(of: table).count == 2)
    while editor.undo() != nil {}
    #expect(editor.tree == first)
  }

  @Test func shouldRemoveTheTableWithItsLastRowOrColumn() {
    var (editor, table, rows) = Self.editor()
    editor.removeRow(rows[0])
    editor.removeRow(rows[1])
    #expect(editor.sketch == "p top")
    while editor.undo() != nil {}
    editor.removeColumn("a", of: table)
    editor.removeColumn("b", of: table)
    #expect(editor.sketch == "p top")
    #expect(editor.selection == .caret(editor.id("top"), 3))
  }

  @Test func shouldPasteAGridAndGrow() {
    var (editor, table, rows) = Self.editor()
    editor.select(.text(TextSelection(.cell(rows[1], column: "b"), caret: 0)))
    editor.paste(grid: GridText.rows("x\ty\nz\n"))
    let grid = editor.tree.table(table)
    #expect(grid?.rows.count == 3 && grid?.columns.count == 3)
    #expect(editor.tree[rows[1]]?.attributes.cells["b"] == "x" && editor.tree[rows[1]]?.attributes.cells["a"] == "3")
    editor.undo()
    #expect(editor.sketch == Self.page)
    editor.caret("top")
    editor.paste(grid: GridText.rows("1\t2\n3"))
    #expect(editor.tree.roots.count == 3)
    #expect(editor.paste(grid: []) == nil)
  }

  @Test func shouldReadCellsAsSpreadsheetsCopyThem() {
    #expect(GridText.rows("a\tb\r\n\tc\r\n") == [["a", "b"], ["", "c"]])
    #expect(GridText.rows("\"two\nlines\"\t\"a \"\"b\"\"\"\nx") == [["two\nlines", "a \"b\""], ["x"]])
    #expect(GridText.rows("\"a\" b\tc") == [["\"a\" b", "c"]])
    #expect(GridText.rows("").isEmpty)
  }

  @Test func shouldShowWordsOfAColumnThatWasRemovedElsewhere() throws {
    let (editor, table, rows) = Self.editor()
    var tree = editor.tree
    tree.update(table) { $0.attributes.tableColumns = [TableColumn(id: "a")] }
    #expect(tree.table(table)?.columns.map(\.id) == ["a", "b"])
    #expect(tree.text(at: .cell(rows[0], column: "b")) == "2")
    #expect(tree.text(at: .cell(rows[0], column: "zzz")) == nil)
    var next = EditorState(tree)
    next.removeColumn("a", of: table)
    #expect(next.sketch == "p top\ntable b\n  row b=2\n  row b=4")
  }

  @Test func shouldMergeAndUndoCellsOneByOne() {
    var (editor, table, rows) = Self.editor()
    editor.select(.text(TextSelection(.cell(rows[0], column: "a"), caret: 1)))
    editor.type("!")
    var stored = editor.base
    stored.setText("theirs", at: .cell(rows[0], column: "b"))
    stored.update(table) { $0.attributes.hasHeaderRow = true }
    editor.rebase(onto: StoredBlocks(stored))
    #expect(editor.tree[rows[0]]?.attributes.cells == ["a": "1!", "b": "theirs"])
    editor.undo()
    #expect(editor.tree[rows[0]]?.attributes.cells == ["a": "1", "b": "theirs"])
    #expect(!editor.isDirty)
  }
}
