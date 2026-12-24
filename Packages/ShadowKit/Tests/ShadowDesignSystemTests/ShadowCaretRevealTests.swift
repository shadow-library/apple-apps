import Foundation
import SwiftUI
import Testing

@testable import ShadowDesignSystem

@Suite("Caret movement")
struct ShadowCaretMovementTests {
  @Test("should follow the end of the selection that moved, and neither end when both did")
  func movedEnd() {
    func caret(_ old: NSRange?, _ new: NSRange, textChanged: Bool = false) -> Int? { ShadowCaretMovement.caret(from: old, to: new, length: 100, textChanged: textChanged) }
    let start = NSRange(location: 4, length: 0)
    #expect(caret(nil, start) == 4)
    #expect(caret(start, NSRange(location: 90, length: 0)) == 90)
    #expect(caret(start, NSRange(location: 4, length: 86)) == 90)
    #expect(caret(NSRange(location: 90, length: 0), NSRange(location: 0, length: 90)) == 0)
    #expect(caret(start, NSRange(location: 0, length: 90)) == nil)
    #expect(caret(NSRange(location: 0, length: 0), NSRange(location: 0, length: 100)) == nil)
    #expect(caret(start, start) == nil)
    #expect(caret(start, start, textChanged: true) == 4)
  }

  @Test("should scroll only as far as the caret needs, and not at all while it is in view")
  func distance() {
    let visible = CGRect(x: 0, y: 100, width: 300, height: 200)
    func distance(_ y: CGFloat, height: CGFloat = 20) -> CGFloat? { ShadowCaretMovement.scroll(toShow: CGRect(x: 0, y: y, width: 2, height: height), in: visible) }
    #expect(distance(100) == nil)
    #expect(distance(280) == nil)
    #expect(distance(290) == 10)
    #expect(distance(60) == -40)
    #expect(distance(150, height: 400) == 50)
  }
}

#if os(macOS)
  import AppKit

  @MainActor
  @Suite("Caret reveal", .serialized, TestTimeLimit.quick)
  struct ShadowCaretRevealTests {
    @Observable
    final class Draft {
      var text: String
      init(_ text: String) { self.text = text }
    }

    private struct Page: View {
      @Bindable var draft: Draft

      var body: some View {
        ScrollView {
          VStack {
            Color.clear.frame(height: 60)
            ShadowTextEditor(text: $draft.text, placeholder: Text(verbatim: "Write")) { _ in Text(verbatim: "") }
            Color.clear.frame(height: 60)
          }
        }
      }
    }

    /// The window is never ordered in, so nothing shows on screen.
    private struct Stage {
      let draft: Draft
      let window: NSWindow
      let textView: NSTextView
      let page: NSScrollView

      @MainActor
      init(words: Int) async throws {
        let sentence = "The Archivist counted the stairs in the dark while the lanterns below went out. "
        let paragraph = String(repeating: sentence, count: 5) + "\n\n"
        draft = Draft(String(repeating: paragraph, count: max(words / 70, 1)))
        window = NSWindow(contentRect: CGRect(x: 0, y: 0, width: 500, height: 400), styleMask: [.titled], backing: .buffered, defer: true)
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: Page(draft: draft))
        window.layoutIfNeeded()
        textView = try #require(window.contentView.flatMap(Self.textView))
        page = try #require(textView.enclosingScrollView?.superview?.enclosingScrollView)
        window.makeFirstResponder(textView)
        textView.setSelectedRange(NSRange(location: 0, length: 0))
        await settle()
      }

      @MainActor
      private static func textView(in view: NSView) -> NSTextView? {
        (view as? NSTextView) ?? view.subviews.lazy.compactMap { textView(in: $0) }.first
      }

      @MainActor
      func settle() async {
        for _ in 0..<4 {
          try? await Task.sleep(for: .milliseconds(20))
          window.layoutIfNeeded()
        }
      }

      @MainActor
      var showsCaret: Bool {
        guard let document = page.documentView else { return false }
        window.contentView?.displayIfNeeded()
        let onScreen = textView.firstRect(forCharacterRange: NSRange(location: textView.selectedRange().location, length: 0), actualRange: nil)
        let caret = document.convert(window.convertFromScreen(onScreen), from: nil)
        return caret.height > 0 && document.visibleRect.contains(CGPoint(x: document.visibleRect.midX, y: caret.midY))
      }

      @MainActor
      var top: CGFloat { page.contentView.bounds.minY }

      @MainActor
      func scroll(to y: CGFloat) {
        page.contentView.scroll(to: CGPoint(x: 0, y: y))
        page.reflectScrolledClipView(page.contentView)
      }
    }

    @Test("should show the caret after a jump to either end, and after a long paste at the end")
    func jumps() async throws {
      let stage = try await Stage(words: 3_000)
      #expect(stage.showsCaret)
      stage.textView.moveToEndOfDocument(nil)
      await stage.settle()
      #expect(stage.top > 1_000)
      #expect(stage.showsCaret)
      stage.textView.insertText(String(repeating: "A new line\n", count: 60), replacementRange: stage.textView.selectedRange())
      await stage.settle()
      #expect(stage.showsCaret)
      stage.textView.moveToBeginningOfDocument(nil)
      await stage.settle()
      #expect(stage.showsCaret)
    }

    @Test("should leave a page scrolled away on purpose until the person types, and keep it still while the caret is in view")
    func staysPut() async throws {
      let stage = try await Stage(words: 3_000)
      stage.scroll(to: 1_500)
      await stage.settle()
      #expect(stage.top == 1_500)
      stage.textView.selectAll(nil)
      await stage.settle()
      #expect(stage.top == 1_500)
      stage.textView.setSelectedRange(NSRange(location: 0, length: 0))
      stage.textView.insertText("x", replacementRange: stage.textView.selectedRange())
      await stage.settle()
      #expect(stage.showsCaret)
      let top = stage.top
      stage.textView.insertText("y", replacementRange: stage.textView.selectedRange())
      await stage.settle()
      #expect(stage.top == top)
    }

    @Test("should find the caret at the end of a 100,000-word chapter in well under a frame after each key")
    func cost() async throws {
      let stage = try await Stage(words: 100_000)
      stage.textView.moveToEndOfDocument(nil)
      await stage.settle()
      #expect(stage.showsCaret)
      let clock = ContinuousClock()
      var costs: [Duration] = []
      for _ in 0..<30 {
        stage.textView.insertText("a", replacementRange: stage.textView.selectedRange())
        costs.append(clock.measure { _ = stage.textView.shadowCaretRect(at: stage.textView.selectedRange().location) })
      }
      #expect(costs.sorted()[costs.count / 2] < .milliseconds(2))
    }
  }
#endif
