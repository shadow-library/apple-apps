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

  private func view(_ text: RichText, role: BlockTextStyle.Role = .body, report: @escaping (BlockTextEvent) -> Void = { _ in }) -> (BlockTextView, BlockTextController) {
    var style = BlockTextStyle()
    style.role = role
    let input = BlockTextController.Input(text: text, theme: BlockTextTheme(style: style), onEvent: report)
    let controller = BlockTextController(input)
    let view = BlockTextView(controller)
    view.frame = CGRect(x: 0, y: 0, width: 400, height: 100)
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
