#if canImport(AppKit) && !canImport(UIKit)
  import AppKit
  import ShadowDesignSystem
  import SwiftUI

  /// Holds the menu or the bar beside the words, in a window of its own so that no edge of the page cuts it off. That window never becomes key: typing goes on in the
  /// text.
  @MainActor
  final class CaretPanel: NSObject {
    /// For the shadow of the glass, which the window would cut off otherwise.
    private static let margin = Spacing.space6

    private let room = CaretPanelRoom()
    private var window: NSPanel?
    private weak var controller: BlockTextController?
    private weak var surface: BlockTextView?
    private var anchor = CGRect.zero
    private var content = CGSize.zero
    private var side: PopupPlacement.Side?
    private var isMenu = false

    /// Shows what the controller has to show beside the anchor, or moves it there.
    func show(_ controller: BlockTextController, anchor: CGRect, of surface: any BlockTextSurface, isMenu: Bool) {
      guard let surface = surface as? BlockTextView, let parent = surface.window, parent.isKeyWindow, PopupPlacement.isShown(anchor, in: surface.visibleRect) else {
        return hide(keepingSide: true)
      }
      if isMenu != self.isMenu || self.surface !== surface { side = nil }
      (self.controller, self.surface, self.anchor, self.isMenu) = (controller, surface, anchor, isMenu)
      if window == nil { open(controller, over: parent, beside: surface) }
      place()
    }

    func hide() { hide(keepingSide: false) }

    private func hide(keepingSide: Bool) {
      if !keepingSide {
        side = nil
        // Otherwise it goes on watching, so that a menu scrolled out of sight comes back with its words.
        NotificationCenter.default.removeObserver(self)
      }
      guard let window else { return }
      window.parent?.removeChildWindow(window)
      window.orderOut(nil)
      window.contentView = nil
      self.window = nil
      content = .zero
    }

    private func open(_ controller: BlockTextController, over parent: NSWindow, beside surface: NSView) {
      let panel = QuietPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
      panel.isReleasedWhenClosed = false
      panel.isOpaque = false
      panel.backgroundColor = .clear
      panel.hasShadow = false
      panel.animationBehavior = .none
      panel.appearance = surface.effectiveAppearance
      room.measured = { [weak self] size in
        self?.content = size
        self?.place()
      }
      panel.contentView = FirstClickHost(rootView: AnyView(CaretPanelContent(controller: controller, room: room).padding(Self.margin).environment(\.appearsActive, true)))
      parent.addChildWindow(panel, ordered: .above)
      window = panel
      follow(parent, surface)
    }

    private func place() {
      guard let window, let surface, let parent = surface.window, let screen = parent.screen else { return }
      // Screens count upwards, so everything is turned over around the top of this one.
      let top = screen.frame.maxY
      func turned(_ rect: CGRect) -> CGRect { CGRect(x: rect.minX, y: top - rect.maxY, width: rect.width, height: rect.height) }
      let words = turned(parent.convertToScreen(surface.convert(anchor, to: nil)))
      let area = turned(screen.visibleFrame).insetBy(dx: Spacing.space2, dy: Spacing.space2)
      let side = side ?? PopupPlacement.side(for: isMenu ? CaretPanelContent.menuHeight : content.height, beside: words, in: area, preferring: isMenu ? .below : .above)
      if content != .zero { self.side = side }
      let size = CGSize(width: area.width, height: PopupPlacement.room(side: side, of: words, in: area))
      if room.size != size { room.size = size }
      let placement = PopupPlacement(content, on: side, of: words, in: area, isRightToLeft: surface.isRightToLeft)
      let frame = turned(placement.frame).insetBy(dx: -Self.margin, dy: -Self.margin)
      if window.frame != frame { window.setFrame(frame, display: true) }
      // Until its content was measured there is nothing to show at the right place.
      window.alphaValue = content == .zero ? 0 : 1
    }

    private func follow(_ parent: NSWindow, _ surface: NSView) {
      let center = NotificationCenter.default
      center.removeObserver(self)
      for name in [NSWindow.didResignKeyNotification, NSWindow.didBecomeKeyNotification, NSWindow.didResizeNotification] {
        center.addObserver(self, selector: #selector(changed), name: name, object: parent)
      }
      guard let clip = surface.enclosingScrollView?.contentView else { return }
      clip.postsBoundsChangedNotifications = true
      center.addObserver(self, selector: #selector(changed), name: NSView.boundsDidChangeNotification, object: clip)
    }

    @objc private func changed() { controller?.refreshPanel() }
  }

  private final class QuietPanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
  }

  /// Its window is never key, and a first click in such a window is lost unless the view asks for it.
  private final class FirstClickHost: NSHostingView<AnyView> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
  }
#endif
