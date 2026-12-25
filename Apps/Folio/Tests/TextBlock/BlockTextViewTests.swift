import FolioCore
import Foundation
import ShadowCore
import SwiftUI
import Testing

@testable import Folio

#if canImport(UIKit)
  import UIKit
#else
  import AppKit
#endif

/// The system's own text view behind a block, which only a Mac or a device can answer for.
@Suite("Block text view", TestTimeLimit.quick)
@MainActor
struct BlockTextViewTests {
  private let words: RichText = "One " + RichText("bold", InlineStyle(marks: .bold)) + " on " + .day("2026-03-09") + " and " + .link("a site", "https://example.com")

  /// Six lines at a width of 400.
  private let paragraph = RichText(String(repeating: "word ", count: 60))
  private let emptyLineBelow: RichText = "One\nTwo\n"

  private func view(
    _ text: RichText, role: BlockTextStyle.Role = .body, width: CGFloat = 400, commands: EditorCommandTarget? = nil, report: @escaping (BlockTextEvent) -> Void = { _ in }
  ) -> (BlockTextView, BlockTextController) {
    var style = BlockTextStyle()
    style.role = role
    let input = BlockTextController.Input(text: text, theme: BlockTextTheme(style: style), commands: commands, onEvent: report)
    let controller = BlockTextController(input)
    let view = BlockTextView(controller)
    view.frame = CGRect(x: 0, y: 0, width: width, height: 100)
    view.configure(input)
    controller.attach(view, input)
    return (view, controller)
  }

  private func type(_ words: String, into view: BlockTextView) {
    #if canImport(UIKit)
      view.insertText(words)
      // Only the owner's typing calls the delegate.
      view.controller?.textChanged()
    #else
      view.insertText(words, replacementRange: NSRange(location: NSNotFound, length: 0))
    #endif
  }

  @Test func shouldHoldEveryStyleWithoutLosingIt() {
    let (view, controller) = view(words)
    #expect(BlockTextRendering.text(in: view.content) == words)
    #expect(controller.text == words)
  }

  @Test func shouldTypeInTheStyleBeforeTheCaret() {
    var texts = [RichText]()
    let (view, controller) = view(RichText("bold", InlineStyle(marks: .bold))) { if case .changed(let text, _, _) = $0 { texts.append(text) } }
    view.place(4..<4)
    controller.selectionChanged()
    type("er", into: view)
    #expect(texts.last == RichText("bolder", InlineStyle(marks: .bold)))
    #expect(controller.selection == 6..<6)
  }

  @Test func shouldGrowWithItsWordsAndWithALineLessRoom() {
    let (one, _) = view("One")
    let (long, _) = view(RichText(String(repeating: "word ", count: 60)))
    let (broken, _) = view("One\nTwo\n")
    let line = one.height(at: 400)
    #expect(line > 10)
    #expect(long.height(at: 400) > line * 2)
    #expect(long.height(at: 200) > long.height(at: 400) * 1.5)
    #expect(broken.height(at: 400) > line * 2.5)
    #expect(long.height(at: 400) == long.height(at: 400))
  }

  @Test("should be as high at a narrower width as a text that is that narrow")
  func shouldMeasureANarrowerWidthThanItsOwn() {
    let (wide, _) = view(paragraph, width: 400)
    let (narrow, _) = view(paragraph, width: 200)
    _ = wide.height(at: 400)
    #expect(wide.height(at: 200) == narrow.height(at: 200))
  }

  @Test("should be as high at a wider width as a text that is that wide")
  func shouldMeasureAWiderWidthThanItsOwn() {
    let (wide, _) = view(paragraph, width: 400)
    let (narrow, _) = view(paragraph, width: 200)
    _ = narrow.height(at: 200)
    #expect(narrow.height(at: 400) == wide.height(at: 400))
  }

  @Test("should have the same height at its own width after it was asked about another")
  func shouldMeasureItsOwnWidthAgainAfterAnother() {
    let (text, _) = view(paragraph)
    let before = text.height(at: 400)
    _ = text.height(at: 200)
    #expect(text.height(at: 400) == before)
  }

  @Test("should be as high where a paragraph is shown as it was measured elsewhere")
  func shouldMeasureAParagraphAsItIsShown() {
    let (asked, _) = view(paragraph, width: 400)
    let (shown, _) = view(paragraph, width: 150)
    #expect(asked.height(at: 150) == shown.height(at: 150))
  }

  @Test("should be as high where an empty last line is shown as it was measured elsewhere")
  func shouldMeasureAnEmptyLastLineAsItIsShown() {
    let (asked, _) = view(emptyLineBelow, width: 400)
    let (shown, _) = view(emptyLineBelow, width: 150)
    #expect(asked.height(at: 150) == shown.height(at: 150))
  }

  @Test("should be as high where an empty heading is shown as it was measured elsewhere")
  func shouldMeasureAnEmptyHeadingAsItIsShown() {
    let (asked, _) = view(.empty, role: .heading(1), width: 0)
    let (shown, _) = view(.empty, role: .heading(1), width: 150)
    #expect(asked.height(at: 150) == shown.height(at: 150))
  }

  @Test("should be as high where the empty last line of a heading is shown as it was measured elsewhere")
  func shouldMeasureAnEmptyLastLineOfAHeadingAsItIsShown() {
    let (asked, _) = view(emptyLineBelow, role: .heading(1), width: 400)
    let (shown, _) = view(emptyLineBelow, role: .heading(1), width: 150)
    #expect(asked.height(at: 150) == shown.height(at: 150))
  }

  @Test("should not grow by its first letter")
  func shouldNotGrowByItsFirstLetter() {
    let (empty, _) = view(.empty, width: 0)
    let (one, _) = view("O", width: 200)
    #expect(abs(empty.height(at: 200) - one.height(at: 200)) <= 2)
  }

  @Test("should be as high where a mention is shown as it was measured elsewhere")
  func shouldMeasureAMentionAsItIsShown() {
    let (asked, _) = view(words, width: 400)
    let (shown, _) = view(words, width: 150)
    #expect(asked.height(at: 150) == shown.height(at: 150))
  }

  /// As on a page: asked before it has a place, then given one.
  @Test("should be as high in its place as it was measured before it had one")
  func shouldBeAsHighInItsPlaceAsItWasMeasuredBefore() {
    let (text, _) = view(paragraph, width: 0)
    let asked = text.height(at: 200)
    text.frame.size.width = 200
    text.sizeChanged()
    #expect(text.height(at: 200) == asked)
  }

  @Test("should be as high in its place as it was measured before it had one, with an empty last line")
  func shouldBeAsHighInItsPlaceWithAnEmptyLastLine() {
    let (text, _) = view(emptyLineBelow, width: 0)
    let asked = text.height(at: 200)
    text.frame.size.width = 200
    text.sizeChanged()
    #expect(text.height(at: 200) == asked)
  }

  /// As when the owner types after a resize: the height comes from the view's own layout again.
  @Test("should measure its new width once its frame was narrowed")
  func shouldMeasureItsNewWidthAfterItsFrameIsNarrowed() {
    let (resized, _) = view(paragraph, width: 400)
    let (narrow, _) = view(paragraph, width: 200)
    _ = resized.height(at: 400)
    resized.frame.size.width = 200
    resized.sizeChanged()
    #expect(resized.height(at: 200) == narrow.height(at: 200))
  }

  @Test("should grow with what is typed as if the words had been there from the start")
  func shouldGrowWithWhatIsTyped() {
    let (typed, controller) = view(emptyLineBelow)
    let (fresh, _) = view("One\nTwo\nThree\n")
    _ = typed.height(at: 400)
    typed.place(8..<8)
    controller.selectionChanged()
    type("Three\n", into: typed)
    #expect(typed.height(at: 400) == fresh.height(at: 400))
  }

  #if !canImport(UIKit)
    // Nothing promises that UIKit's rectangles are up to date before a layout pass.

    /// Higher than any window, with lines that wrap: only their real heights say where the last one is.
    @Test("should know where the caret at the end of a long text is before anything was typed")
    func shouldKnowTheEndOfALongTextInItsPlace() {
      let code = (0..<300).map { "line \($0) " + String(repeating: "word ", count: $0 % 7 * 9) }.joined(separator: "\n")
      let (placed, _) = view(RichText(code), width: 0)
      let height = placed.height(at: 300)
      placed.frame.size.width = 300
      #expect(abs(placed.caretRect(at: placed.content.length).maxY - height) <= 8)
    }

    @Test("should keep the lines on the screen when it is asked about another width")
    func shouldKeepItsLinesWhenAskedAboutAnotherWidth() {
      let (text, _) = view(paragraph)
      _ = text.height(at: 400)
      let before = text.rects(of: 0..<300)
      _ = text.height(at: 200)
      #expect(text.rects(of: 0..<300) == before)
    }

    @Test("should wrap its lines anew when its frame is narrowed")
    func shouldWrapAnewWhenItsFrameIsNarrowed() {
      let (resized, _) = view(paragraph, width: 400)
      let (narrow, _) = view(paragraph, width: 200)
      _ = resized.height(at: 400)
      resized.frame.size.width = 200
      #expect(resized.rects(of: 0..<300).count == narrow.rects(of: 0..<300).count)
    }
  #endif

  @Test func shouldBeALineHighWithoutWords() {
    let (empty, _) = view(.empty)
    let (one, _) = view("One")
    #expect(abs(empty.height(at: 400) - one.height(at: 400)) <= 2)
  }

  @Test func shouldKnowWhereACaretIs() {
    let (view, _) = view("One two\nthree")
    _ = view.height(at: 400)
    let (start, middle, below) = (view.caretRect(at: 0), view.caretRect(at: 4), view.caretRect(at: 8))
    #expect(start.minX < middle.minX)
    #expect(below.minY >= start.maxY - 1)
    #expect(view.unit(at: CGPoint(x: middle.midX, y: middle.midY)) == 4)
    #expect(view.rects(of: 0..<3).count == 1)
    #expect(view.rect(of: 0..<13).height > start.height)
  }

  @Test func shouldKeepTheKeysOfUndoForThePage() throws {
    var undone = 0
    let (view, _) = view("One")
    var input = BlockTextController.Input(text: "One", theme: BlockTextTheme(style: BlockTextStyle()))
    input.undo = BlockTextUndo(canUndo: { true }, canRedo: { false }, undo: { undone += 1 }, redo: {})
    view.configure(input)
    type("s", into: view)
    let manager = try #require(view.undoManager)
    #expect(manager.canUndo)
    #expect(!manager.canRedo)
    manager.undo()
    #expect(undone == 1)
  }

  #if canImport(UIKit)
    private func moveKey(_ input: String, possible: Set<EditorCommand>) -> UIKeyCommand? {
      let commands = EditorCommandTarget(isActive: { _ in false }, canPerform: { possible.contains($0) }, perform: { _ in })
      let (view, controller) = view("One", commands: commands)
      // The view does not keep its controller, and without one it has only the system's keys.
      return withExtendedLifetime(controller) { view.keyCommands?.first { $0.input == input && $0.modifierFlags == [.command, .shift] } }
    }

    @Test("should take Shift-Command-Up before the system selects text with it")
    func shouldTakeTheKeyThatMovesABlockUp() {
      #expect(moveKey(UIKeyCommand.inputUpArrow, possible: [.moveUp])?.wantsPriorityOverSystemBehavior == true)
    }

    @Test("should take Shift-Command-Down before the system selects text with it")
    func shouldTakeTheKeyThatMovesABlockDown() {
      #expect(moveKey(UIKeyCommand.inputDownArrow, possible: [.moveDown])?.wantsPriorityOverSystemBehavior == true)
    }

    @Test("should leave Shift-Command-Up to the system where the block cannot move up")
    func shouldLeaveTheKeyOfABlockThatCannotMoveUp() {
      #expect(moveKey(UIKeyCommand.inputUpArrow, possible: [.moveDown]) == nil)
    }
  #endif

  @Test func shouldShortenAMentionThatIsWiderThanItsLine() {
    var theme = BlockTextTheme(style: BlockTextStyle())
    theme.textSize = .large
    let mention = MentionAttachment(
      InlineSpan("A title that is far too long for a narrow column", InlineStyle(target: .page(PageID(UUID.v7())))),
      look: MentionLook(title: String(repeating: "Long ", count: 40)),
      theme: theme)
    #expect(mention.bounds.width > 400)
    #expect(mention.attachmentBounds(for: nil, proposedLineFragment: CGRect(x: 0, y: 0, width: 200, height: 20), glyphPosition: .zero, characterIndex: 0).width == 200)
  }
}
