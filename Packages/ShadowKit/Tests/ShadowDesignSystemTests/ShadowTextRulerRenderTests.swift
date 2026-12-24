#if os(macOS)
  import AppKit
  import SwiftUI
  import Testing

  @testable import ShadowDesignSystem

  @MainActor
  @Suite("Text editor ruler", TestTimeLimit.quick)
  struct ShadowTextRulerRenderTests {
    private static let width: CGFloat = 320
    nonisolated private static let sentence = "The Archivist counted the stairs in the dark while the lanterns below went out one by one — a half-hearted, well-worn ritual. "

    nonisolated private static let samples: [String] = [
      "", "One line", "Two\n\nbreaks\n", String(repeating: sentence, count: 7), String(repeating: sentence + "\n\n", count: 400),
      String(repeating: "灯塔守护者慢慢走过河边，每一扇窗户都暗了下来。", count: 40), String(repeating: "one 👩‍👩‍👧‍👦 two 🎉 three ", count: 60),
      String(repeating: "مشى حارس المصباح ببطء على طول النهر ", count: 40), String(repeating: "https://example.com/averyveryverylongpathwithoutanybreaks/", count: 30),
    ]

    private static func textView(in view: NSView) -> NSTextView? {
      if let textView = view as? NSTextView { return textView }
      return view.subviews.lazy.compactMap { textView(in: $0) }.first
    }

    @Test("should give the text view room for every line it draws, with no more than a spare line", arguments: samples.indices)
    func shouldFitEveryLine(index: Int) throws {
      let editor = ShadowTextEditor(text: .constant(Self.samples[index]), placeholder: Text(verbatim: "Write")) { _ in Text(verbatim: "") }
      let hosting = NSHostingView(rootView: editor.frame(width: Self.width).fixedSize(horizontal: false, vertical: true))
      hosting.frame = CGRect(origin: .zero, size: hosting.fittingSize)
      hosting.layoutSubtreeIfNeeded()
      let textView = try #require(Self.textView(in: hosting))
      let layoutManager = try #require(textView.textLayoutManager)
      layoutManager.ensureLayout(for: layoutManager.documentRange)
      let room = textView.enclosingScrollView?.contentView.bounds.height ?? textView.frame.height
      let drawn = layoutManager.usageBoundsForTextContainer.height
      #expect(room >= drawn)
      #expect(room <= max(drawn + 40, ShadowFieldMetrics(kind: .multiline).minHeight))
    }
  }
#endif
