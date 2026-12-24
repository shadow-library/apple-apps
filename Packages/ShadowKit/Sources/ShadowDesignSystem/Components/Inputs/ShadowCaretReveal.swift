import SwiftUI

#if os(macOS)
  import AppKit
#else
  import UIKit
#endif

nonisolated enum ShadowCaretMovement {
  /// The end that moved. Select All from either end of the text looks like growing to the other, so a selection of everything leaves the page alone.
  static func caret(from old: NSRange?, to new: NSRange, length: Int, textChanged: Bool) -> Int? {
    guard new.length == 0 || new.length < length else { return nil }
    guard let old, old != new else { return new.length == 0 && (old == nil || textChanged) ? new.location : nil }
    if new.length == 0 || old.upperBound == new.upperBound { return new.location }
    return old.location == new.location ? new.upperBound : nil
  }

  /// The least vertical move that shows `caret`, or nil while it is in view.
  static func scroll(toShow caret: CGRect, in visible: CGRect) -> CGFloat? {
    if caret.minY < visible.minY { return caret.minY - visible.minY }
    if caret.maxY > visible.maxY { return min(caret.maxY - visible.maxY, caret.minY - visible.minY) }
    return nil
  }
}

/// A text view that does not scroll by itself leaves the page around it where it was when the caret jumps, as Command-Down does, and then types out of sight.
struct ShadowCaretReveal {
  /// UIKit tells only its delegate, which SwiftUI owns, that the selection moved; on iOS a jump without typing is seen only through this value.
  let selection: TextSelection?

  func makeCoordinator() -> ShadowCaretRevealer { ShadowCaretRevealer() }
}

@MainActor
final class ShadowCaretRevealer: NSObject {
  // Pasted text grows the editor only after the change is known, so a resize this soon after one looks again.
  private static let settling = Duration.milliseconds(250)
  private static let margin = Spacing.space2
  // Positions of text not drawn yet are estimates; a jump settles once the text around the caret is laid out.
  private static let maximumPasses = 4

  weak var probe: ShadowCaretProbe?
  var selection: TextSelection?
  private weak var foundTextView: ShadowPlatformTextView?
  private var lastRange: NSRange?
  private var target: Int?
  private var textChanged = false
  private var isScheduled = false
  private var passes = 0
  private var changedAt: ContinuousClock.Instant?

  func changed(text: Bool) {
    textChanged = textChanged || text
    changedAt = .now
    passes = 0
    schedule()
  }

  func resized() {
    guard let changedAt, ContinuousClock.now - changedAt < Self.settling else { return }
    schedule()
  }

  private func schedule() {
    guard !isScheduled else { return }
    isScheduled = true
    DispatchQueue.main.async { [weak self] in self?.reveal() }
  }

  private func reveal() {
    isScheduled = false
    guard let textView, textView.isShadowFocused else {
      lastRange = nil
      target = nil
      return
    }
    let range = textView.shadowSelectedRange
    if range != lastRange || textChanged { target = ShadowCaretMovement.caret(from: lastRange, to: range, length: textView.shadowLength, textChanged: textChanged) }
    lastRange = range
    textChanged = false
    guard let target, !textView.isShadowDragging else { return }
    passes += 1
    if textView.shadowReveal(target, margin: Self.margin), passes < Self.maximumPasses { schedule() }
  }

  var textView: ShadowPlatformTextView? {
    if let foundTextView, foundTextView.window != nil { return foundTextView }
    var ancestor = probe?.superview
    while let container = ancestor {
      if let match = container.shadowTextViews.first(where: covers) {
        foundTextView = match
        return match
      }
      ancestor = container.superview
    }
    return nil
  }

  private func covers(_ textView: ShadowPlatformTextView) -> Bool {
    guard let probe else { return false }
    let frame = probe.convert(textView.bounds, from: textView)
    return probe.bounds.contains(CGPoint(x: frame.midX, y: frame.midY))
  }

  func observe(_ name: Notification.Name, action: Selector) {
    NotificationCenter.default.addObserver(self, selector: action, name: name, object: nil)
  }

  @objc func textDidChange(_ notification: Notification) {
    if notification.object as? ShadowPlatformTextView === textView { changed(text: true) }
  }

  @objc func selectionDidChange(_ notification: Notification) {
    if notification.object as? ShadowPlatformTextView === textView { changed(text: false) }
  }
}

#if os(macOS)
  typealias ShadowPlatformTextView = NSTextView

  final class ShadowCaretProbe: NSView {
    weak var revealer: ShadowCaretRevealer?

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func setFrameSize(_ newSize: NSSize) {
      super.setFrameSize(newSize)
      revealer?.resized()
    }
  }

  extension ShadowCaretReveal: NSViewRepresentable {
    func makeNSView(context: Context) -> ShadowCaretProbe {
      let probe = ShadowCaretProbe()
      probe.revealer = context.coordinator
      context.coordinator.probe = probe
      context.coordinator.observe(NSText.didChangeNotification, action: #selector(ShadowCaretRevealer.textDidChange))
      context.coordinator.observe(NSTextView.didChangeSelectionNotification, action: #selector(ShadowCaretRevealer.selectionDidChange))
      return probe
    }

    func updateNSView(_ probe: ShadowCaretProbe, context: Context) {}
  }

  extension NSView {
    fileprivate var shadowTextViews: [NSTextView] { subviews.flatMap { view in (view as? NSTextView).map { [$0] } ?? view.shadowTextViews } }
  }

  extension NSTextView {
    fileprivate var isShadowFocused: Bool { window?.firstResponder === self }
    fileprivate var isShadowDragging: Bool { NSEvent.pressedMouseButtons != 0 }
    fileprivate var shadowSelectedRange: NSRange { selectedRange() }
    fileprivate var shadowLength: Int { textStorage?.length ?? 0 }

    fileprivate func shadowReveal(_ location: Int, margin: CGFloat) -> Bool {
      guard let page = enclosingScrollView?.superview?.enclosingScrollView, let document = page.documentView, let line = shadowCaretRect(at: location) else { return false }
      let caret = document.convert(line, from: self).insetBy(dx: 0, dy: -margin)
      let clip = page.contentView
      let insets = clip.contentInsets
      var visible = document.convert(clip.bounds, from: clip)
      visible.origin.y += document.isFlipped ? insets.top : insets.bottom
      visible.size.height -= insets.top + insets.bottom
      guard let distance = ShadowCaretMovement.scroll(toShow: caret, in: visible) else { return false }
      clip.scroll(to: CGPoint(x: clip.bounds.minX, y: clip.bounds.minY + distance))
      page.reflectScrolledClipView(clip)
      return true
    }

    // `firstRect(forCharacterRange:)` is empty for text off screen, which is the only text this looks for.
    func shadowCaretRect(at location: Int) -> CGRect? {
      guard let layout = textLayoutManager, let start = layout.location(layout.documentRange.location, offsetBy: location) else { return nil }
      let range = NSTextRange(location: start)
      layout.ensureLayout(for: range)
      var rect: CGRect?
      layout.enumerateTextSegments(in: range, type: .standard, options: .rangeNotRequired) { _, segment, _, _ in
        rect = segment
        return false
      }
      return rect.map { $0.offsetBy(dx: textContainerOrigin.x, dy: textContainerOrigin.y) }
    }
  }
#else
  typealias ShadowPlatformTextView = UITextView

  final class ShadowCaretProbe: UIView {
    weak var revealer: ShadowCaretRevealer?

    override func layoutSubviews() {
      super.layoutSubviews()
      revealer?.resized()
    }
  }

  extension ShadowCaretReveal: UIViewRepresentable {
    func makeUIView(context: Context) -> ShadowCaretProbe {
      let probe = ShadowCaretProbe()
      probe.isUserInteractionEnabled = false
      probe.revealer = context.coordinator
      context.coordinator.probe = probe
      context.coordinator.selection = selection
      context.coordinator.observe(UITextView.textDidChangeNotification, action: #selector(ShadowCaretRevealer.textDidChange))
      return probe
    }

    func updateUIView(_ probe: ShadowCaretProbe, context: Context) {
      guard context.coordinator.selection != selection else { return }
      context.coordinator.selection = selection
      context.coordinator.changed(text: false)
    }
  }

  extension UIView {
    fileprivate var shadowTextViews: [UITextView] { subviews.flatMap { view in (view as? UITextView).map { [$0] } ?? view.shadowTextViews } }
  }

  extension UITextView {
    fileprivate var isShadowFocused: Bool { isFirstResponder }
    fileprivate var shadowSelectedRange: NSRange { selectedRange }
    fileprivate var shadowLength: Int { textStorage.length }

    fileprivate var isShadowDragging: Bool {
      let isSelecting = gestureRecognizers?.contains { $0.state == .began || $0.state == .changed } ?? false
      return isSelecting || shadowPage.map { $0.isTracking || $0.isDecelerating } ?? false
    }

    private var shadowPage: UIScrollView? {
      var ancestor = superview
      while let view = ancestor {
        if let page = view as? UIScrollView, page.isScrollEnabled { return page }
        ancestor = view.superview
      }
      return nil
    }

    fileprivate func shadowReveal(_ location: Int, margin: CGFloat) -> Bool {
      guard let page = shadowPage, let position = position(from: beginningOfDocument, offset: location) else { return false }
      let caret = page.convert(caretRect(for: position), from: self).insetBy(dx: 0, dy: -margin)
      guard let distance = ShadowCaretMovement.scroll(toShow: caret, in: page.bounds.inset(by: page.adjustedContentInset)) else { return false }
      page.setContentOffset(CGPoint(x: page.contentOffset.x, y: page.contentOffset.y + distance), animated: false)
      return true
    }
  }
#endif
