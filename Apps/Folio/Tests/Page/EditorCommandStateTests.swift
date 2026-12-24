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
