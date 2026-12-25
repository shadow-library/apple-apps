#if canImport(UIKit)
  import ShadowDesignSystem
  import SwiftUI
  import UIKit

  /// Holds the menu or the bar beside the words, above everything else in the window and never under the keyboard.
  @MainActor
  final class CaretPanel: NSObject {
    private let room = CaretPanelRoom()
    private var host: UIHostingController<AnyView>?
    private weak var controller: BlockTextController?
    private weak var surface: BlockTextView?
    private var anchor = CGRect.zero
    private var content = CGSize.zero
    private var side: PopupPlacement.Side?
    private var isMenu = false
    private var scrolling: NSKeyValueObservation?

    /// Shows what the controller has to show beside the anchor, or moves it there.
    func show(_ controller: BlockTextController, anchor: CGRect, of surface: any BlockTextSurface, isMenu: Bool) {
      guard let surface = surface as? BlockTextView, let window = surface.window,
        PopupPlacement.isShown(surface.convert(anchor, to: window), in: area(of: window, beside: surface))
      else {
        return hide(keepingSide: true)
      }
      if isMenu != self.isMenu || self.surface !== surface { side = nil }
      (self.controller, self.surface, self.anchor, self.isMenu) = (controller, surface, anchor, isMenu)
      if host == nil { open(controller, in: window, beside: surface) }
      place()
    }

    func hide() { hide(keepingSide: false) }

    private func hide(keepingSide: Bool) {
      if !keepingSide {
        side = nil
        // Otherwise watching the page goes on, so that a menu scrolled out of sight comes back with its words.
        scrolling = nil
      }
      guard let host else { return }
      host.view.removeFromSuperview()
      self.host = nil
      content = .zero
    }

    private func open(_ controller: BlockTextController, in window: UIWindow, beside surface: BlockTextView) {
      room.measured = { [weak self] size in
        self?.content = size
        self?.place()
      }
      let host = UIHostingController(rootView: AnyView(CaretPanelContent(controller: controller, room: room)))
      host.safeAreaRegions = []
      host.view.backgroundColor = .clear
      host.view.isHidden = true
      window.addSubview(host.view)
      self.host = host
      NotificationCenter.default.removeObserver(self)
      NotificationCenter.default.addObserver(self, selector: #selector(changed), name: UIResponder.keyboardDidChangeFrameNotification, object: nil)
      scrolling = surface.enclosingScrollView?.observe(\.contentOffset) { [weak self] _, _ in MainActor.assumeIsolated { self?.changed() } }
    }

    private func place() {
      guard let host, let surface, let window = surface.window else { return }
      let area = area(of: window, beside: surface)
      let words = surface.convert(anchor, to: window)
      let wanted = isMenu ? CaretPanelContent.menuHeight : content.height
      let side = side ?? PopupPlacement.side(for: wanted, beside: words, in: area, preferring: isMenu ? .below : .above)
      if content != .zero { self.side = side }
      let size = CGSize(width: area.width, height: PopupPlacement.room(side: side, of: words, in: area))
      if room.size != size { room.size = size }
      host.view.isHidden = content == .zero
      host.view.frame = content == .zero ? area : PopupPlacement(content, on: side, of: words, in: area, isRightToLeft: surface.isRightToLeft).frame
    }

    /// What neither the keyboard with its bar nor the edges of the screen take.
    private func area(of window: UIWindow, beside surface: BlockTextView) -> CGRect {
      var area = window.bounds.inset(by: window.safeAreaInsets)
      // The bar is in the window of the keyboard.
      let bar = surface.inputAccessoryView.flatMap { bar in bar.window.map { window.convert(bar.convert(bar.bounds, to: nil), from: $0) } }
      let top = PopupPlacement.top(ofKeyboard: window.keyboardLayoutGuide.layoutFrame, with: bar, in: window.bounds)
      area.size.height = max(min(top, area.maxY) - area.minY, 0)
      return area.insetBy(dx: Spacing.space2, dy: Spacing.space1)
    }

    @objc private func changed() { controller?.refreshPanel() }
  }
#endif
