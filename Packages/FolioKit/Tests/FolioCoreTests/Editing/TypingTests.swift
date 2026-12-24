import Foundation
import Testing

@testable import FolioCore

@Suite("Typing and undoing", TestTimeLimit.quick)
struct TypingTests {
  private static let start = Date(timeIntervalSince1970: 1000)

  @Test func shouldUndoOneStretchOfTypingAtATime() {
    var editor = EditorState(sketch: "p")
    editor.caret("p")
    editor.type("one ", at: Self.start)
    editor.type("two ", at: Self.start + 1.5)
    editor.type("three", at: Self.start + 1.6)
    #expect(editor.sketch == "p one two three")
    editor.undo()
    #expect(editor.sketch == "p one ", "a new word after a pause is a new step")
    #expect(editor.selection == .caret(editor.tree.roots[0], 4))
    editor.undo()
    #expect(editor.sketch == "p")
    #expect(!editor.canUndo && !editor.isDirty)
    editor.redo()
    editor.redo()
    #expect(editor.sketch == "p one two three" && !editor.canRedo)
  }

  @Test func shouldEndAStepAtAPauseInsideAWordOnlyWhenItIsLong() {
    var editor = EditorState(sketch: "p")
    editor.caret("p")
    editor.type("on", at: Self.start)
    editor.type("e", at: Self.start + 2)
    editor.type("!", at: Self.start + 6)
    editor.undo()
    #expect(editor.sketch == "p one")
    editor.undo()
    #expect(editor.sketch == "p")
  }

  @Test func shouldEndAStepWhenTheCaretMovesOrABlockIsSplit() {
    var editor = EditorState(sketch: "p abc\np def")
    let (first, second) = (editor.id("abc"), editor.id("def"))
    editor.caret("abc", 3)
    editor.type("1", at: Self.start)
    editor.select(.caret(first, 0))
    editor.type("2", at: Self.start)
    editor.select(.caret(second, 0))
    editor.type("3", at: Self.start)
    editor.splitBlock(second, at: 1)
    editor.type("4", at: Self.start)
    #expect(editor.sketch == "p 2abc1\np 3\np 4def")
    for expected in ["p 2abc1\np 3\np def", "p 2abc1\np 3def", "p 2abc1\np def", "p abc1\np def", "p abc\np def"] {
      editor.undo()
      #expect(editor.sketch == expected)
    }
  }

  @Test func shouldFollowATextViewThatTellsOfItsSelectionFirst() {
    var editor = EditorState(sketch: "p abc")
    let id = editor.id("abc")
    editor.select(.caret(id, 3))
    for text in ["abcd", "abcde", "abcd"] {
      let end = text.utf16.count
      editor.select(.caret(id, end))
      editor.setText(RichText(text), of: .text(id), selection: end..<end, at: Self.start)
    }
    #expect(editor.undo() == .caret(id, 3))
    #expect(editor.sketch == "p abc" && !editor.canUndo)
  }

  @Test func shouldForgetWhatWasUndoneAfterANewEdit() {
    var editor = EditorState(sketch: "p abc")
    editor.caret("abc", 3)
    editor.type("d")
    editor.undo()
    editor.type("e")
    #expect(!editor.canRedo && editor.redo() == nil)
  }

  @Test func shouldKeepTheMarkOfAStepThroughUndoAndRedo() {
    var editor = EditorState(sketch: "p abc")
    editor.caret("abc", 3)
    #expect(editor.undoMark == nil && editor.redoMark == nil)
    editor.stepMark = 4
    editor.type("d", at: Self.start)
    editor.stepMark = 5
    editor.type("e", at: Self.start)
    #expect(editor.undoMark == 5, "typing that goes on is as new as its last letter")
    editor.toggle(.bold, over: editor.id("abcde"))
    editor.stepMark = 9
    editor.undo()
    editor.undo()
    #expect(editor.sketch == "p abc" && editor.undoMark == nil && editor.redoMark == 5)
    editor.redo()
    #expect(editor.undoMark == 5 && editor.redoMark == 5)
  }

  @Test func shouldLimitTheStepsItKeeps() {
    var editor = EditorState(sketch: "p abc")
    let id = editor.id("abc")
    for _ in 0..<(EditorState.undoLimit + 5) { editor.toggle(.bold, over: id) }
    var steps = 0
    while editor.undo() != nil { steps += 1 }
    #expect(steps == EditorState.undoLimit)
  }

  @Test func shouldNotCutACharacterOrAMention() {
    var editor = EditorState(sketch: "p a\u{1F469}\u{200D}\u{1F680}b")
    let id = editor.tree.roots[0]
    #expect(editor.select(.caret(id, 3)) == .caret(id, 1))
    #expect(editor.select(.caret(id, 5)) == .caret(id, 6))
    editor.select(.text(TextSelection(.text(id), 2..<4)))
    #expect(editor.selection == .text(TextSelection(.text(id), 1..<6)))
    editor.insertText("x", in: .text(id), at: Self.start)
    #expect(editor.sketch == "p axb")
    editor.select(.caret(id, 3))
    editor.insertMention(.page(.new()), label: "Plan")
    #expect(editor.selection == .caret(id, 7))
    #expect(editor.select(.caret(id, 6)) == .caret(id, 7))
    editor.insertText("", replacing: 6..<7, in: .text(id), at: Self.start)
    #expect(editor.sketch == "p axb", "part of a mention goes with all of it")
    editor.undo()
    #expect(editor.whole(4..<5, in: .text(id)) == 3..<7 && editor.whole(0..<1, in: .caption(id)) == nil)
  }

  @Test func shouldTypeInTheStyleAskedFor() {
    var editor = EditorState(sketch: "p ab")
    let id = editor.id("ab")
    editor.caret("ab", 2)
    #expect(editor.toggle(.bold) != nil)
    #expect(editor.activeMarks == .bold && !editor.canUndo)
    editor.type("cd")
    #expect(editor.tree[id]?.text == RichText([InlineSpan("ab"), InlineSpan("cd", InlineStyle(marks: .bold))]))
    editor.toggle(.bold)
    editor.type("e")
    #expect(editor.tree[id]?.text.spans.last == InlineSpan("e"))
    editor.toggle(.italic)
    editor.caret("abcde", 1)
    #expect(editor.typingStyle == .plain, "moving the caret forgets the style")
  }

  @Test func shouldKeepCodePlain() {
    var editor = EditorState(sketch: "code let")
    let id = editor.id("let")
    editor.setText(RichText("let x", InlineStyle(marks: .bold)), of: .text(id), selection: 5..<5, at: Self.start)
    #expect(editor.tree[id]?.text == "let x")
    #expect(editor.toggle(.bold) == nil)
    editor.type("**a**", shortcuts: true)
    #expect(editor.sketch == "code let x**a**")
  }

  @Test func shouldEditCaptions() {
    var editor = EditorState(sketch: "image Sunset\ndivider")
    let place = TextPlace.caption(editor.tree.roots[0])
    editor.insertText("!", in: place, at: Self.start)
    #expect(editor.sketch == "image Sunset!\ndivider")
    #expect(editor.setText("x", of: .text(editor.tree.roots[0]), selection: 0..<0, at: Self.start) == nil)
    #expect(editor.setText("x", of: .caption(editor.tree.roots[1]), selection: 0..<0, at: Self.start) == nil)
  }
}

extension EditorState {
  fileprivate mutating func toggle(_ mark: TextMarks, over id: BlockID) {
    select(.blocks([id]))
    toggle(mark)
  }
}
