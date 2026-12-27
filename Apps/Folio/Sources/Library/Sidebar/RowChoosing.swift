import SwiftUI

#if os(macOS)
  import AppKit
#endif

extension View {
  /// Chooses a row of the sidebar with a click or a tap, and leaves the press that drags it to the list.
  func choosing(_ item: SidebarItem, in outline: SidebarOutline) -> some View { onRowClick { outline.choose(item) } }

  /// Does `action` for a click on a row of a list whose rows can be dragged.
  func onRowClick(_ action: @escaping () -> Void) -> some View { modifier(RowClick(action: action)) }
}

private struct RowClick: ViewModifier {
  let action: () -> Void

  func body(content: Content) -> some View {
    #if os(macOS)
      // A gesture in a row would keep the press that a drag of it begins with from the list.
      content.background { ClickReader(onClick: action) }.accessibilityAction(.default, action)
    #else
      content.simultaneousGesture(TapGesture().onEnded(action))
    #endif
  }
}

#if os(macOS)
  /// Reads clicks on its place and takes none of them away.
  private struct ClickReader: NSViewRepresentable {
    let onClick: () -> Void

    func makeNSView(context: Context) -> ClickReaderView { ClickReaderView() }
    func updateNSView(_ view: ClickReaderView, context: Context) { view.onClick = onClick }
  }

  private final class ClickReaderView: NSView {
    var onClick: (() -> Void)?
    private var monitor: Any?
    /// Where the button went down, in the window.
    private var press: NSPoint?

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func viewDidMoveToWindow() {
      super.viewDidMoveToWindow()
      if let monitor { NSEvent.removeMonitor(monitor) }
      monitor = nil
      guard window != nil else { return }
      monitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .leftMouseUp]) { [weak self] event in
        self?.read(event)
        return event
      }
    }

    private func read(_ event: NSEvent) {
      guard event.type == .leftMouseDown else { return release() }
      press = isOverRow(event) ? event.locationInWindow : nil
      guard press != nil else { return }
      // The list follows the mouse in a loop of its own, which keeps the release to itself. The default mode comes back when that loop is over.
      RunLoop.main.perform(inModes: [.default]) { [weak self] in MainActor.assumeIsolated { self?.release() } }
    }

    /// While a drag goes on the button is still down.
    private func release() {
      guard let press, let window, NSEvent.pressedMouseButtons & 1 == 0 else { return }
      self.press = nil
      let end = window.mouseLocationOutsideOfEventStream
      if hypot(end.x - press.x, end.y - press.y) < Self.slack { onClick?() }
    }

    /// Rows go on below the bar at the top of the window, whose buttons are not theirs.
    private func isOverRow(_ event: NSEvent) -> Bool {
      guard let window, event.window === window, window.isKeyWindow, !event.modifierFlags.contains(.control) else { return false }
      guard visibleRect.contains(convert(event.locationInWindow, from: nil)), let scroller = enclosingScrollView else { return false }
      let frame = window.contentView?.superview ?? window.contentView
      return frame?.hitTest(event.locationInWindow)?.isDescendant(of: scroller) ?? false
    }

    private static let slack: CGFloat = 4
  }
#endif
