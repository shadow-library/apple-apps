import FolioCore
import Testing

@testable import Folio

@Suite("Editor menu state", TestTimeLimit.quick)
nonisolated struct EditorCommandStateTests {
  private static func editor(_ branches: [BlockBranch]) -> EditorState { EditorState(BlockTree(.new(), branches)) }

  @Test func shouldOnlyInsertWithoutACaret() {
    let state = EditorCommandState(Self.editor([BlockBranch(Block(.paragraph, "One"))]))
    #expect(state.active.isEmpty)
    #expect(state.possible == [.insertImage, .insertFile, .insertTable, .insertDivider, .insertPage, .insertDatabase, .insertTemplate])
  }

  @Test func shouldShowTheMarksAndTypeOfTheSelection() {
    let line = Block(.heading2, RichText([InlineSpan("bold", InlineStyle(marks: [.bold, .italic], highlight: .yellow)), InlineSpan(" rest", InlineStyle(marks: .bold))]))
    var editor = Self.editor([BlockBranch(line)])
    editor.select(.text(TextSelection(.text(line.id), 0..<4)))
    #expect(EditorCommandState(editor).active == [.bold, .italic, .highlight, .heading2])
    editor.select(.text(TextSelection(.text(line.id), 0..<9)))
    #expect(EditorCommandState(editor).active == [.bold, .heading2])
    editor.select(.blocks([line.id]))
    #expect(EditorCommandState(editor).active == [.bold, .heading2])
    #expect(!EditorCommandState(editor).possible.contains(.link) && EditorCommandState(editor).possible.contains(.bold))
  }

  @Test func shouldKnowTheLinkTheCaretIsIn() {
    let line = Block(.paragraph, RichText([InlineSpan("a "), InlineSpan("link", InlineStyle(target: .url("https://example.com")))]))
    var editor = Self.editor([BlockBranch(line)])
    editor.select(.caret(line.id, 4))
    #expect(EditorCommandState(editor).active.contains(.link))
    editor.select(.caret(line.id, 0))
    #expect(!EditorCommandState(editor).active.contains(.link) && EditorCommandState(editor).possible.contains(.link))
  }

  @Test func shouldKeepCodePlain() {
    let code = Block(.code, "let a = 1")
    var editor = Self.editor([BlockBranch(code)])
    editor.select(.caret(code.id, 2))
    let state = EditorCommandState(editor)
    #expect(state.possible.isDisjoint(with: [.bold, .code, .highlight, .link, .insertDate]) && state.possible.contains(.text) && state.active == [.codeBlock])
  }

  @Test func shouldClearFormattingOnlyWhereThereIsSome() {
    let (plain, bold) = (Block(.paragraph, "One"), Block(.todo, "Two " + RichText("bold", InlineStyle(marks: .bold))))
    let link = Block(.paragraph, RichText("site", InlineStyle(target: .url("https://example.com"))))
    var image = Block(.image)
    image.attributes.caption = RichText("A lake", InlineStyle(color: .blue))
    var row = Block(.tableRow)
    row.attributes.cells = ["a": RichText("Cell", InlineStyle(highlight: .green))]
    var table = Block(.table)
    table.attributes.tableColumns = [TableColumn(id: "a")]
    var editor = Self.editor([plain, bold, link, image].map { BlockBranch($0) } + [BlockBranch(table, [BlockBranch(row)])])
    func isOffered(_ selection: EditorSelection) -> Bool {
      editor.select(selection)
      return EditorCommandState(editor).possible.contains(.clearFormatting)
    }
    #expect(!isOffered(.none) && !isOffered(.caret(plain.id, 1)) && !isOffered(.blocks([plain.id, link.id])))
    #expect(!isOffered(.text(TextSelection(.text(bold.id), 0..<4))) && isOffered(.text(TextSelection(.text(bold.id), 0..<5))))
    #expect(isOffered(.caret(bold.id, 8)), "what is typed there would be bold")
    #expect(isOffered(.blocks([plain.id, bold.id])))
    #expect(isOffered(.text(TextSelection(.caption(image.id), 0..<1))) && isOffered(.text(TextSelection(.cell(row.id, column: "a"), 0..<4))))
  }

  /// What the menu allows is what the editor then does, for every block of a page with some of everything.
  @Test func shouldAllowWhatTheEditorDoes() {
    let row = BlockBranch(Block(.tableRow))
    let tree = [
      BlockBranch(Block(.paragraph, "One"), [BlockBranch(Block(.todo, "Nested")), BlockBranch(Block(.divider))]),
      BlockBranch(Block(.divider)),
      BlockBranch(Block(.bulleted, "Two"), [BlockBranch(Block(.numbered, "Deep"), [BlockBranch(Block(.quote, "Deeper"))])]),
      BlockBranch(Block(.table), [row, BlockBranch(Block(.tableRow))]),
      BlockBranch(Block(.columns), [BlockBranch(Block(.column), [BlockBranch(Block(.paragraph, "Left"))]), BlockBranch(Block(.column), [BlockBranch(Block(.code, "Right"))])]),
      BlockBranch(Block(.toggle, "Last")),
    ]
    let editor = Self.editor(tree)
    for id in editor.tree.ordered where editor.tree[id]?.type != .known(.columns) && editor.tree[id]?.type != .known(.column) {
      var editor = editor
      editor.select(.blocks([id]))
      let state = EditorCommandState(editor)
      let commands: [(EditorCommand, (inout EditorState) -> EditorSelection?)] = [
        (.indent, { $0.indent([id]) }), (.outdent, { $0.outdent([id]) }), (.moveUp, { $0.moveUp([id]) }), (.moveDown, { $0.moveDown([id]) }),
        (.duplicate, { $0.duplicate([id]) }), (.toggleCheck, { $0.toggleCheck([id]) }), (.quote, { $0.turnInto(.quote, [id]) }),
      ]
      for (command, run) in commands {
        var changed = editor
        let isDone = run(&changed) != nil && changed.tree != editor.tree
        let isAlready = command == .quote && editor.tree[id]?.type == .known(.quote)
        #expect(state.possible.contains(command) == isDone || isAlready, "\(command) on \(String(describing: editor.tree[id]?.type))")
      }
    }
  }
}
