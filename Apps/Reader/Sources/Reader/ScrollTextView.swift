import ReaderCore
import ShadowDesignSystem
import SwiftUI

#if canImport(UIKit)
  import UIKit
#else
  import AppKit
#endif

enum ReaderKeyCommand: Equatable {
  case forward
  case back
  case left
  case right

  func step(isRightToLeft: Bool) -> Int {
    switch self {
    case .forward: 1
    case .back: -1
    case .right: isRightToLeft ? -1 : 1
    case .left: isRightToLeft ? 1 : -1
    }
  }
}

struct ScrollEvents {
  var settled: (ReadingAnchor, Bool) -> Void = { _, _ in }
  var nearEdge: (VerticalEdge) -> Void = { _ in }
  var userMoved: () -> Void = {}
  var tapped: (CGPoint, CGSize) -> Void = { _, _ in }
  var link: (URL) -> Void = { _ in }
  var image: (FittedImageAttachment) -> Void = { _ in }
  var key: (ReaderKeyCommand) -> Void = { _ in }
}

final class ScrollSurfaceController {
  fileprivate var pager: ((Int) -> Void)?

  func page(by screens: Int) { pager?(screens) }
}

struct ScrollHighlight: Equatable {
  let chapter: ChapterID
  let ranges: [NSRange]
  let id: UUID
}

struct ScrollTextView {
  let chapters: [RenderedChapter]
  let contentKey: [String]
  let navigation: ReaderNavigation?
  let highlight: ScrollHighlight?
  let palette: ReaderPalette
  let margins: CGSize
  let reduceMotion: Bool
  let controller: ScrollSurfaceController
  let events: ScrollEvents

  func makeCoordinator() -> ScrollTextCoordinator { ScrollTextCoordinator() }

  fileprivate func apply(to storage: NSMutableAttributedString, coordinator: ScrollTextCoordinator, replace: (NSAttributedString) -> Void) {
    coordinator.events = events
    coordinator.reduceMotion = reduceMotion
    coordinator.highlightColor = PlatformColor(palette.highlight)
    controller.pager = { [weak coordinator] screens in coordinator?.page(by: screens) }
    coordinator.placement.receive(navigation)
    if contentKey != coordinator.key {
      if !coordinator.key.isEmpty, contentKey.starts(with: coordinator.key) {
        storage.append(coordinator.appended(Array(chapters.suffix(contentKey.count - coordinator.key.count))))
      } else {
        coordinator.applied = nil
        replace(coordinator.content(chapters))
        coordinator.placement.textReplaced()
      }
      coordinator.key = contentKey
    }
    coordinator.applyHighlight(highlight, to: storage)
  }
}

final class ScrollTextCoordinator: NSObject {
  fileprivate var joined = JoinedChapters()
  fileprivate var key: [String] = []
  fileprivate var events = ScrollEvents()
  fileprivate var placement = ScrollPlacement()
  fileprivate var applied: (id: UUID, ranges: [NSRange])?
  fileprivate var isProgrammatic = false
  fileprivate var isUserScrolling = false
  fileprivate var lastWidth: CGFloat = 0
  fileprivate var reduceMotion = false
  fileprivate var highlightColor = PlatformColor.clear
  private let panels = PanelBackdrop()
  fileprivate weak var storedView: AnyObject?
  fileprivate var settleTask: Task<Void, Never>?

  fileprivate func content(_ chapters: [RenderedChapter]) -> NSAttributedString {
    joined.reset()
    let text = NSMutableAttributedString()
    for chapter in chapters { text.append(joined.append(chapter)) }
    return text
  }

  fileprivate func appended(_ chapters: [RenderedChapter]) -> NSAttributedString {
    let text = NSMutableAttributedString()
    for chapter in chapters { text.append(joined.append(chapter)) }
    return text
  }

  fileprivate func applyHighlight(_ highlight: ScrollHighlight?, to storage: NSMutableAttributedString) {
    if let applied, applied.id != highlight?.id {
      for range in applied.ranges where NSMaxRange(range) <= storage.length { storage.removeAttribute(.backgroundColor, range: range) }
      self.applied = nil
    }
    guard let highlight, applied == nil, let segment = joined.segment(of: highlight.chapter) else { return }
    let ranges = highlight.ranges.map { NSRange(location: $0.location + segment.base, length: $0.length) }.filter { NSMaxRange($0) <= storage.length }
    for range in ranges { storage.addAttribute(.backgroundColor, value: highlightColor, range: range) }
    applied = (highlight.id, ranges)
  }

  fileprivate func report(top: Int?, bottom: Int?, atDocumentEnd: Bool) {
    guard let top, let anchor = joined.anchor(atOffset: top, visibleEnd: bottom ?? top, atDocumentEnd: atDocumentEnd) else { return }
    placement.showed(anchor)
    events.settled(anchor, anchor.fraction == .end)
  }

  fileprivate func userScrolled() {
    isUserScrolling = true
    placement.userScrolled()
    events.userMoved()
  }

  fileprivate func tapped(at point: CGPoint, offset: Int?, in text: NSAttributedString, location: CGPoint, size: CGSize) {
    if let offset, let url = TextGeometry.link(at: offset, in: text) {
      events.link(url)
    } else if let offset, let image = TextGeometry.image(at: offset, in: text) {
      events.image(image)
    } else {
      events.tapped(location, size)
    }
  }
}

#if canImport(UIKit)
  final class ReadingUITextView: UITextView {
    private static let scrollingKeys: Set<UIKeyboardHIDUsage> = [
      .keyboardUpArrow, .keyboardDownArrow, .keyboardPageUp, .keyboardPageDown, .keyboardHome, .keyboardEnd, .keyboardSpacebar,
    ]

    var onLayout: (() -> Void)?
    var onUserScroll: (() -> Void)?

    override func layoutSubviews() {
      super.layoutSubviews()
      onLayout?()
    }

    override func accessibilityScroll(_ direction: UIAccessibilityScrollDirection) -> Bool {
      onUserScroll?()
      return super.accessibilityScroll(direction)
    }

    override func pressesBegan(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
      if presses.contains(where: { $0.key.map { Self.scrollingKeys.contains($0.keyCode) } ?? false }) { onUserScroll?() }
      super.pressesBegan(presses, with: event)
    }
  }

  extension ScrollTextView: UIViewRepresentable {
    func makeUIView(context: Context) -> ReadingUITextView {
      let view = ReadingUITextView(usingTextLayoutManager: true)
      view.isEditable = false
      view.isSelectable = true
      view.backgroundColor = .clear
      view.alwaysBounceVertical = true
      view.contentInsetAdjustmentBehavior = .never
      view.textContainer.lineFragmentPadding = 0
      view.adjustsFontForContentSizeCategory = false
      view.linkTextAttributes = [:]
      view.accessibilityIdentifier = ReaderAccessibilityID.page
      view.delegate = context.coordinator
      let tap = UITapGestureRecognizer(target: context.coordinator, action: #selector(ScrollTextCoordinator.tapped(_:)))
      tap.cancelsTouchesInView = false
      tap.delegate = context.coordinator
      view.addGestureRecognizer(tap)
      view.onLayout = { [weak view, coordinator = context.coordinator] in
        guard let view else { return }
        coordinator.layoutChanged(view)
      }
      view.onUserScroll = { [weak coordinator = context.coordinator] in coordinator?.userScrolled() }
      context.coordinator.storedView = view
      return view
    }

    func updateUIView(_ view: ReadingUITextView, context: Context) {
      let coordinator = context.coordinator
      let inset = UIEdgeInsets(top: margins.height, left: margins.width, bottom: margins.height, right: margins.width)
      if view.textContainerInset != inset {
        view.textContainerInset = inset
        coordinator.placement.textReplaced()
      }
      view.indicatorStyle = palette.isDark ? .white : .black
      apply(to: view.textStorage, coordinator: coordinator) { view.attributedText = $0 }
      coordinator.scrollToPending(view)
    }
  }

  extension ScrollTextCoordinator: UITextViewDelegate, UIGestureRecognizerDelegate {
    fileprivate func layoutChanged(_ view: UITextView) {
      guard view.bounds.width > 0 else { return }
      if let manager = view.textLayoutManager {
        panels.update(in: view, manager: manager, origin: CGPoint(x: view.textContainerInset.left, y: view.textContainerInset.top))
      }
      if view.bounds.width != lastWidth {
        lastWidth = view.bounds.width
        placement.textReplaced()
      }
      scrollToPending(view)
    }

    fileprivate func scrollToPending(_ view: UITextView) {
      guard view.bounds.width > 0, let manager = view.textLayoutManager, let target = placement.target(in: joined) else { return }
      guard let y = TextGeometry.y(ofOffset: target.offset, in: manager) else { return }
      isProgrammatic = true
      let maximum = max(0, view.contentSize.height - view.bounds.height)
      let top = target.offset == 0 ? 0 : y + view.textContainerInset.top
      view.setContentOffset(CGPoint(x: 0, y: min(max(0, top), max(maximum, top))), animated: false)
      placement.placed(target.anchor)
      isProgrammatic = false
      settle(view)
    }

    fileprivate func page(by screens: Int) {
      guard let view = storedView as? UITextView else { return }
      let step = max(view.bounds.height - 3 * view.textContainerInset.top, view.bounds.height * 0.6)
      let maximum = max(0, view.contentSize.height - view.bounds.height)
      let target = min(max(0, view.contentOffset.y + step * CGFloat(screens)), maximum)
      isUserScrolling = true
      placement.userScrolled()
      view.setContentOffset(CGPoint(x: 0, y: target), animated: !reduceMotion)
      if reduceMotion { settle(view) }
    }

    private func settle(_ view: UITextView) {
      guard let manager = view.textLayoutManager else { return }
      let top = view.contentOffset.y - view.textContainerInset.top
      let bottom = view.contentOffset.y + view.bounds.height - view.textContainerInset.top
      let atEnd = view.contentOffset.y >= view.contentSize.height - view.bounds.height - 2
      report(top: TextGeometry.lineStart(atY: max(0, top), in: manager), bottom: TextGeometry.lineStart(atY: max(0, bottom - 2), in: manager), atDocumentEnd: atEnd)
      isUserScrolling = false
    }

    func scrollViewWillBeginDragging(_ scrollView: UIScrollView) {
      userScrolled()
    }

    func scrollViewDidScroll(_ scrollView: UIScrollView) {
      guard !isProgrammatic, let view = scrollView as? UITextView, view.bounds.height > 0 else { return }
      let remaining = view.contentSize.height - view.contentOffset.y - view.bounds.height
      if remaining < view.bounds.height * 1.5 { events.nearEdge(.bottom) }
      if view.contentOffset.y < view.bounds.height * 0.5, isUserScrolling { events.nearEdge(.top) }
      if let manager = view.textLayoutManager, let top = TextGeometry.lineStart(atY: max(0, view.contentOffset.y - view.textContainerInset.top), in: manager) {
        placement.showed(joined.anchor(atOffset: top, visibleEnd: top, atDocumentEnd: false))
      }
    }

    func scrollViewDidEndDecelerating(_ scrollView: UIScrollView) {
      if let view = scrollView as? UITextView { settle(view) }
    }

    func scrollViewDidEndDragging(_ scrollView: UIScrollView, willDecelerate decelerate: Bool) {
      if !decelerate, let view = scrollView as? UITextView { settle(view) }
    }

    func scrollViewDidEndScrollingAnimation(_ scrollView: UIScrollView) {
      if let view = scrollView as? UITextView { settle(view) }
    }

    func textView(_ textView: UITextView, primaryActionFor textItem: UITextItem, defaultAction: UIAction) -> UIAction? {
      nil
    }

    func textView(_ textView: UITextView, menuConfigurationFor textItem: UITextItem, defaultMenu: UIMenu) -> UITextItem.MenuConfiguration? {
      nil
    }

    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool {
      true
    }

    @objc fileprivate func tapped(_ recognizer: UITapGestureRecognizer) {
      guard let view = recognizer.view as? UITextView, recognizer.state == .ended, view.selectedRange.length == 0 else { return }
      let location = recognizer.location(in: view)
      let point = CGPoint(x: location.x - view.textContainerInset.left, y: location.y - view.textContainerInset.top)
      let offset = view.textLayoutManager.flatMap { TextGeometry.offset(at: point, in: $0) }
      let visible = CGPoint(x: location.x, y: location.y - view.contentOffset.y)
      tapped(at: point, offset: offset, in: view.textStorage, location: visible, size: view.bounds.size)
    }
  }
#else
  final class ReadingNSTextView: NSTextView {
    var onKey: ((ReaderKeyCommand) -> Void)?
    var onLayout: (() -> Void)?
    var onUserScroll: (() -> Void)?

    override func layout() {
      super.layout()
      onLayout?()
    }

    override func keyDown(with event: NSEvent) {
      guard let command = ReaderKeys.command(for: event), let onKey else {
        if ReaderKeys.scrolls(event) { onUserScroll?() }
        super.keyDown(with: event)
        return
      }
      onKey(command)
    }
  }

  final class ReadingNSScrollView: NSScrollView {
    var onUserScroll: (() -> Void)?

    override func scrollWheel(with event: NSEvent) {
      onUserScroll?()
      super.scrollWheel(with: event)
    }
  }

  final class ReadingScroller: NSScroller {
    var onUserScroll: (() -> Void)?

    override func mouseDown(with event: NSEvent) {
      onUserScroll?()
      super.mouseDown(with: event)
    }
  }

  enum ReaderKeys {
    private static let modifiers: NSEvent.ModifierFlags = [.shift, .control, .option, .command]
    private static let scrollingKeys: Set<NSEvent.SpecialKey> = [.upArrow, .downArrow, .pageUp, .pageDown, .home, .end]

    static func scrolls(_ event: NSEvent) -> Bool {
      event.specialKey.map(scrollingKeys.contains) ?? (event.charactersIgnoringModifiers == " ")
    }

    static func command(for event: NSEvent) -> ReaderKeyCommand? {
      let held = event.modifierFlags.intersection(modifiers)
      if event.charactersIgnoringModifiers == " ", held.isSubset(of: .shift) { return held.contains(.shift) ? .back : .forward }
      guard held.isEmpty else { return nil }
      switch event.specialKey {
      case .rightArrow?: return .right
      case .leftArrow?: return .left
      case .pageDown?: return .forward
      case .pageUp?: return .back
      default: break
      }
      switch event.charactersIgnoringModifiers {
      case "j": return .forward
      case "k": return .back
      default: return nil
      }
    }
  }

  extension ScrollTextView: NSViewRepresentable {
    func makeNSView(context: Context) -> ReadingNSScrollView {
      let scroll = ReadingNSScrollView()
      let scroller = ReadingScroller()
      scroll.verticalScroller = scroller
      scroll.hasVerticalScroller = true
      scroll.drawsBackground = false
      scroll.autohidesScrollers = true
      let view = ReadingNSTextView(usingTextLayoutManager: true)
      view.isEditable = false
      view.isSelectable = true
      view.drawsBackground = false
      view.isRichText = true
      view.minSize = .zero
      view.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
      view.isVerticallyResizable = true
      view.isHorizontallyResizable = false
      view.autoresizingMask = [.width]
      view.textContainer?.widthTracksTextView = true
      view.textContainer?.lineFragmentPadding = 0
      view.linkTextAttributes = [:]
      view.setAccessibilityIdentifier(ReaderAccessibilityID.page)
      view.delegate = context.coordinator
      let click = NSClickGestureRecognizer(target: context.coordinator, action: #selector(ScrollTextCoordinator.clicked(_:)))
      click.delaysPrimaryMouseButtonEvents = false
      view.addGestureRecognizer(click)
      scroll.documentView = view
      scroll.contentView.postsBoundsChangedNotifications = true
      scroll.contentView.postsFrameChangedNotifications = true
      let userScrolled: () -> Void = { [weak coordinator = context.coordinator] in coordinator?.userScrolled() }
      scroll.onUserScroll = userScrolled
      scroller.onUserScroll = userScrolled
      view.onUserScroll = userScrolled
      view.onLayout = { [weak view, weak coordinator = context.coordinator] in
        guard let view else { return }
        coordinator?.drawPanels(in: view)
      }
      context.coordinator.observe(scroll)
      context.coordinator.storedView = view
      return scroll
    }

    func updateNSView(_ scroll: ReadingNSScrollView, context: Context) {
      guard let view = scroll.documentView as? ReadingNSTextView, let storage = view.textStorage else { return }
      let coordinator = context.coordinator
      view.onKey = { [events] command in events.key(command) }
      let inset = NSSize(width: margins.width, height: margins.height)
      if view.textContainerInset != inset {
        view.textContainerInset = inset
        coordinator.placement.textReplaced()
      }
      scroll.scrollerKnobStyle = palette.isDark ? .light : .dark
      apply(to: storage, coordinator: coordinator) { storage.setAttributedString($0) }
      coordinator.scrollToPending(view)
    }
  }

  extension ScrollTextCoordinator: NSTextViewDelegate {
    fileprivate func observe(_ scroll: NSScrollView) {
      let center = NotificationCenter.default
      center.addObserver(self, selector: #selector(boundsChanged(_:)), name: NSView.boundsDidChangeNotification, object: scroll.contentView)
      center.addObserver(self, selector: #selector(frameChanged(_:)), name: NSView.frameDidChangeNotification, object: scroll.contentView)
      center.addObserver(self, selector: #selector(liveScrollStarted(_:)), name: NSScrollView.willStartLiveScrollNotification, object: scroll)
    }

    fileprivate func drawPanels(in view: NSTextView) {
      guard let manager = view.textLayoutManager else { return }
      panels.update(in: view, manager: manager, origin: view.textContainerOrigin)
    }

    @objc private func liveScrollStarted(_ notification: Notification) {
      userScrolled()
    }

    @objc private func boundsChanged(_ notification: Notification) {
      guard !isProgrammatic, let view = storedView as? NSTextView, let clip = notification.object as? NSClipView else { return }
      drawPanels(in: view)
      let visible = clip.documentVisibleRect
      let height = visible.height
      if view.bounds.height - visible.maxY < height * 1.5 { events.nearEdge(.bottom) }
      if visible.minY < height * 0.5, isUserScrolling { events.nearEdge(.top) }
      if let manager = view.textLayoutManager, let top = TextGeometry.lineStart(atY: max(0, visible.minY - view.textContainerOrigin.y), in: manager) {
        placement.showed(joined.anchor(atOffset: top, visibleEnd: top, atDocumentEnd: false))
      }
      settleLater()
    }

    @objc private func frameChanged(_ notification: Notification) {
      guard let view = storedView as? NSTextView, let clip = notification.object as? NSClipView, clip.bounds.width != lastWidth else { return }
      lastWidth = clip.bounds.width
      placement.textReplaced()
      scrollToPending(view)
    }

    private func settleLater() {
      settleTask?.cancel()
      settleTask = Task { [weak self] in
        try? await Task.sleep(for: .milliseconds(300))
        guard !Task.isCancelled, let self, let view = self.storedView as? NSTextView else { return }
        self.settle(view)
      }
    }

    private func settle(_ view: NSTextView) {
      guard let manager = view.textLayoutManager, let visible = view.enclosingScrollView?.documentVisibleRect else { return }
      let origin = view.textContainerOrigin.y
      let atEnd = visible.maxY >= view.bounds.height - 2
      report(
        top: TextGeometry.lineStart(atY: max(0, visible.minY - origin), in: manager), bottom: TextGeometry.lineStart(atY: max(0, visible.maxY - origin - 2), in: manager),
        atDocumentEnd: atEnd)
      isUserScrolling = false
    }

    fileprivate func scrollToPending(_ view: NSTextView) {
      guard view.bounds.width > 0, let manager = view.textLayoutManager, let target = placement.target(in: joined) else { return }
      guard let y = TextGeometry.y(ofOffset: target.offset, in: manager) else { return }
      isProgrammatic = true
      view.layoutSubtreeIfNeeded()
      view.scroll(NSPoint(x: 0, y: target.offset == 0 ? 0 : y + view.textContainerOrigin.y))
      placement.placed(target.anchor)
      isProgrammatic = false
      settleLater()
    }

    fileprivate func page(by screens: Int) {
      guard let view = storedView as? NSTextView, let scroll = view.enclosingScrollView else { return }
      let visible = scroll.documentVisibleRect
      let step = max(visible.height - 3 * view.textContainerInset.height, visible.height * 0.6)
      let maximum = max(0, view.bounds.height - visible.height)
      isUserScrolling = true
      placement.userScrolled()
      view.scroll(NSPoint(x: 0, y: min(max(0, visible.minY + step * CGFloat(screens)), maximum)))
    }

    func textView(_ textView: NSTextView, clickedOnLink link: Any, at charIndex: Int) -> Bool {
      let url = (link as? URL) ?? (link as? String).flatMap(URL.init(string:))
      if let url, ReaderLinks.isAllowed(url) { events.link(url) }
      return true
    }

    @objc fileprivate func clicked(_ recognizer: NSClickGestureRecognizer) {
      guard let view = recognizer.view as? NSTextView, recognizer.state == .ended, view.selectedRange().length == 0, let storage = view.textStorage else { return }
      let location = recognizer.location(in: view)
      let point = CGPoint(x: location.x - view.textContainerOrigin.x, y: location.y - view.textContainerOrigin.y)
      let offset = view.textLayoutManager.flatMap { TextGeometry.offset(at: point, in: $0) }
      if let offset, TextGeometry.link(at: offset, in: storage) != nil { return }
      let visible = view.visibleRect
      tapped(at: point, offset: offset, in: storage, location: CGPoint(x: location.x - visible.minX, y: location.y - visible.minY), size: visible.size)
    }
  }
#endif
