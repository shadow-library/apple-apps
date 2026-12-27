#if os(macOS)
  import AppKit
  import SwiftUI
  import UniformTypeIdentifiers

  extension View {
    /// Lets a row of a `List` with a selection be dragged. On macOS 27 such a list begins no drag for `itemProvider`, and one for `onDrag` only once.
    func listRowDrag<Preview: View>(_ contents: @escaping () -> [UTType: Data], @ViewBuilder preview: @escaping () -> Preview) -> some View {
      modifier(ListRowDrag(contents: contents, preview: preview))
    }
  }

  private struct ListRowDrag<Preview: View>: ViewModifier {
    let contents: () -> [UTType: Data]
    let preview: () -> Preview
    @Environment(\.self) private var environment
    @Environment(\.displayScale) private var scale

    func body(content: Content) -> some View {
      content.background {
        DragReader(contents: contents) {
          let renderer = ImageRenderer(content: preview().environment(\.self, environment))
          renderer.scale = scale
          return renderer.nsImage
        }
        // Accessibility finds nothing under a view of AppKit, even one that lets clicks through.
        .accessibilityHidden(true)
      }
    }
  }

  private struct DragReader: NSViewRepresentable {
    let contents: () -> [UTType: Data]
    let image: () -> NSImage?

    func makeNSView(context: Context) -> DragReaderView { DragReaderView() }

    func updateNSView(_ view: DragReaderView, context: Context) {
      view.contents = contents
      view.image = image
    }
  }

  private final class DragReaderView: NSView, NSDraggingSource {
    var contents: () -> [UTType: Data] = { [:] }
    var image: () -> NSImage? = { nil }
    private var monitor: Any?

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func viewDidMoveToWindow() {
      super.viewDidMoveToWindow()
      if let monitor { NSEvent.removeMonitor(monitor) }
      monitor = nil
      guard window != nil else { return }
      monitor = NSEvent.addLocalMonitorForEvents(matching: .leftMouseDown) { [weak self] event in
        guard let self, isOverListRow(event), isDragged(from: event) else { return event }
        begin(with: event)
        return nil
      }
    }

    /// The list follows a press in a loop of its own, so this looks ahead first. A release stays in the queue, and the list gets the whole click.
    private func isDragged(from press: NSEvent) -> Bool {
      guard let window else { return false }
      while let next = window.nextEvent(matching: [.leftMouseDragged, .leftMouseUp], until: .distantFuture, inMode: .eventTracking, dequeue: false) {
        guard next.type == .leftMouseDragged else { return false }
        _ = window.nextEvent(matching: .leftMouseDragged)
        if hypot(next.locationInWindow.x - press.locationInWindow.x, next.locationInWindow.y - press.locationInWindow.y) >= Self.slack { return true }
      }
      return false
    }

    private func begin(with press: NSEvent) {
      let pasted = NSPasteboardItem()
      for (type, data) in contents() { pasted.setData(data, forType: NSPasteboard.PasteboardType(type.identifier)) }
      let item = NSDraggingItem(pasteboardWriter: pasted)
      let image = image()
      let point = convert(press.locationInWindow, from: nil)
      let size = image?.size ?? NSSize(width: 1, height: 1)
      item.setDraggingFrame(NSRect(x: point.x - Self.slack, y: point.y - size.height / 2, width: size.width, height: size.height), contents: image)
      beginDraggingSession(with: [item], event: press, source: self)
    }

    func draggingSession(_ session: NSDraggingSession, sourceOperationMaskFor context: NSDraggingContext) -> NSDragOperation {
      context == .withinApplication ? [.move, .copy, .generic] : .copy
    }

    private static let slack: CGFloat = 4
  }

  extension NSView {
    /// Whether a press is on this part of a list's row. Rows go on below the bar at the top of the window, whose buttons are not theirs.
    func isOverListRow(_ event: NSEvent) -> Bool {
      guard let window, event.window === window, window.isKeyWindow, !event.modifierFlags.contains(.control) else { return false }
      guard visibleRect.contains(convert(event.locationInWindow, from: nil)), let scroller = enclosingScrollView else { return false }
      let frame = window.contentView?.superview ?? window.contentView
      return frame?.hitTest(event.locationInWindow)?.isDescendant(of: scroller) ?? false
    }
  }
#endif
