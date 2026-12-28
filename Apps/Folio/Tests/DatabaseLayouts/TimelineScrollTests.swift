#if os(macOS)
  import AppKit
  import FolioCore
  import ShadowDesignSystem
  import SwiftUI
  import Testing

  @testable import Folio

  @MainActor
  @Suite("A long timeline on screen", TestTimeLimit.standard)
  struct TimelineScrollTests {
    @Observable
    final class Shown {
      var snapshot: DatabaseSnapshot
      init(_ snapshot: DatabaseSnapshot) { self.snapshot = snapshot }
    }

    private struct Host: View {
      let model: DatabaseModel
      let shown: Shown
      var body: some View { DatabaseTimelineLayout(model: model, snapshot: shown.snapshot).frame(width: 700, height: 400) }
    }

    private static let (head, line): (CGFloat, CGFloat) = (48, 32)

    @Test("should bring a new row at the end into sight, with every line where its number says")
    func shouldRevealNewRow() async throws {
      let open = try await OpenDatabase(.timeline)
      for index in 0..<120 { _ = try await open.bench.add("Row \(index)", index % 5) }
      let model = DatabaseModel(database: open.bench.database, style: .page, services: open.services, window: open.window)
      let shown = Shown(try await open.bench.snapshot())
      let window = NSWindow(contentRect: CGRect(x: 0, y: 0, width: 700, height: 400), styleMask: [.titled], backing: .buffered, defer: false)
      window.isReleasedWhenClosed = false
      defer { window.close() }
      window.contentView = NSHostingView(
        rootView: Host(model: model, shown: shown).environment(open.services).environment(open.window).environment(open.window.navigator).shadowTheme())
      window.orderFront(nil)
      try await LibraryBench.until { Self.scroll(in: window.contentView) != nil }
      let scroll = try #require(Self.scroll(in: window.contentView))
      #expect(scroll.documentView?.frame.height == Self.head + 121 * Self.line)

      let row = try await open.bench.add("", 1)
      let next = try await open.bench.snapshot()
      model.startEditing(added: row, in: nil)
      shown.snapshot = next
      try await LibraryBench.until { scroll.contentView.bounds.minY > 0 && !Self.fields(in: window.contentView).isEmpty }
      let seen = scroll.convert(scroll.bounds, to: nil).intersection(try #require(window.contentView).frame)
      let editor = try #require(Self.fields(in: window.contentView).first)
      let place = editor.convert(editor.bounds, to: nil)
      #expect(place.minY >= seen.minY && place.maxY <= seen.maxY - Self.head)
      #expect(scroll.documentView?.frame.height == Self.head + 122 * Self.line)
    }

    private static func fields(in view: NSView?) -> [NSView] {
      guard let view else { return [] }
      return view is NSTextField ? [view] : view.subviews.flatMap { fields(in: $0) }
    }

    private static func scroll(in view: NSView?) -> NSScrollView? {
      guard let view else { return nil }
      if let scroll = view as? NSScrollView, (scroll.documentView?.frame.height ?? 0) > scroll.bounds.height { return scroll }
      return view.subviews.lazy.compactMap { self.scroll(in: $0) }.first
    }
  }
#endif
