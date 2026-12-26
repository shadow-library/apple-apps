import SwiftUI

#if canImport(UIKit)
  import UIKit
#else
  import AppKit
#endif

struct PageEvents {
  var tapped: (CGPoint, CGSize) -> Void = { _, _ in }
  var link: (URL) -> Void = { _ in }
  var image: (FittedImageAttachment) -> Void = { _ in }
  var footnote: (FootnoteReference) -> Void = { _ in }
  var key: (ReaderKeyCommand) -> Void = { _ in }
}

struct PageTextView {
  let text: NSAttributedString
  let insets: CGSize
  let containerSize: CGSize
  let events: PageEvents

  func makeCoordinator() -> PageTextCoordinator { PageTextCoordinator() }
}

/// The storage owns its layout manager, and a text view made from a container owns neither.
private struct PanelTextSystem {
  let storage = NSTextStorage()
  let container = NSTextContainer(size: .zero)

  init() {
    let manager = PanelLayoutManager()
    storage.addLayoutManager(manager)
    manager.addTextContainer(container)
  }
}

final class PageTextCoordinator: NSObject {
  fileprivate var events = PageEvents()
  fileprivate var shown: NSAttributedString?
  fileprivate var system: PanelTextSystem?

  fileprivate func tapped(index: Int?, in text: NSAttributedString, location: CGPoint, size: CGSize) {
    if let index, let url = TextGeometry.link(at: index, in: text) {
      events.link(url)
    } else if let index, let image = TextGeometry.image(at: index, in: text) {
      events.image(image)
    } else if let index, let footnote = TextGeometry.footnote(at: index, in: text) {
      events.footnote(footnote)
    } else {
      events.tapped(location, size)
    }
  }
}

#if canImport(UIKit)
  extension PageTextView: UIViewRepresentable {
    func makeUIView(context: Context) -> UITextView {
      let system = PanelTextSystem()
      context.coordinator.system = system
      let view = UITextView(frame: .zero, textContainer: system.container)
      view.isEditable = false
      view.isSelectable = true
      view.isScrollEnabled = false
      view.backgroundColor = .clear
      view.textContainer.lineFragmentPadding = 0
      view.textContainer.widthTracksTextView = false
      view.textContainer.heightTracksTextView = false
      view.adjustsFontForContentSizeCategory = false
      view.linkTextAttributes = [:]
      view.delegate = context.coordinator
      view.setContentCompressionResistancePriority(.defaultLow, for: .vertical)
      view.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
      let tap = UITapGestureRecognizer(target: context.coordinator, action: #selector(PageTextCoordinator.tapped(_:)))
      tap.cancelsTouchesInView = false
      tap.delegate = context.coordinator
      view.addGestureRecognizer(tap)
      return view
    }

    func updateUIView(_ view: UITextView, context: Context) {
      context.coordinator.events = events
      let inset = UIEdgeInsets(top: insets.height, left: insets.width, bottom: 0, right: insets.width)
      if view.textContainerInset != inset { view.textContainerInset = inset }
      if view.textContainer.size != containerSize { view.textContainer.size = containerSize }
      guard context.coordinator.shown !== text else { return }
      context.coordinator.shown = text
      view.attributedText = text
    }
  }

  extension PageTextCoordinator: UITextViewDelegate, UIGestureRecognizerDelegate {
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
      let index = view.layoutManager.characterIndex(for: point, in: view.textContainer, fractionOfDistanceBetweenInsertionPoints: nil)
      let glyph = view.layoutManager.glyphIndexForCharacter(at: index)
      let rect = view.layoutManager.boundingRect(forGlyphRange: NSRange(location: glyph, length: 1), in: view.textContainer)
      tapped(index: rect.contains(point) ? index : nil, in: view.textStorage, location: location, size: view.bounds.size)
    }
  }
#else
  extension PageTextView: NSViewRepresentable {
    func makeNSView(context: Context) -> ReadingNSTextView {
      let system = PanelTextSystem()
      context.coordinator.system = system
      let view = ReadingNSTextView(frame: .zero, textContainer: system.container)
      view.isEditable = false
      view.isSelectable = true
      view.drawsBackground = false
      view.isVerticallyResizable = false
      view.isHorizontallyResizable = false
      view.textContainer?.lineFragmentPadding = 0
      view.textContainer?.widthTracksTextView = false
      view.textContainer?.heightTracksTextView = false
      view.linkTextAttributes = [:]
      view.delegate = context.coordinator
      let click = NSClickGestureRecognizer(target: context.coordinator, action: #selector(PageTextCoordinator.clicked(_:)))
      click.delaysPrimaryMouseButtonEvents = false
      view.addGestureRecognizer(click)
      return view
    }

    func updateNSView(_ view: ReadingNSTextView, context: Context) {
      context.coordinator.events = events
      view.onKey = { [events] command in events.key(command) }
      let inset = NSSize(width: insets.width, height: insets.height)
      if view.textContainerInset != inset { view.textContainerInset = inset }
      if let container = view.textContainer, container.size != containerSize { container.size = containerSize }
      guard context.coordinator.shown !== text else { return }
      context.coordinator.shown = text
      view.textStorage?.setAttributedString(text)
    }
  }

  extension PageTextCoordinator: NSTextViewDelegate {
    func textView(_ textView: NSTextView, clickedOnLink link: Any, at charIndex: Int) -> Bool {
      let url = (link as? URL) ?? (link as? String).flatMap(URL.init(string:))
      if let url, ReaderLinks.isAllowed(url) { events.link(url) }
      return true
    }

    @objc fileprivate func clicked(_ recognizer: NSClickGestureRecognizer) {
      guard let view = recognizer.view as? NSTextView, recognizer.state == .ended, view.selectedRange().length == 0, let storage = view.textStorage else { return }
      let location = recognizer.location(in: view)
      let point = CGPoint(x: location.x - view.textContainerOrigin.x, y: location.y - view.textContainerOrigin.y)
      var hit: Int?
      if let manager = view.layoutManager, let container = view.textContainer {
        let index = manager.characterIndex(for: point, in: container, fractionOfDistanceBetweenInsertionPoints: nil)
        let rect = manager.boundingRect(forGlyphRange: NSRange(location: manager.glyphIndexForCharacter(at: index), length: 1), in: container)
        if rect.contains(point) { hit = index }
      }
      if let hit, TextGeometry.link(at: hit, in: storage) != nil { return }
      tapped(index: hit, in: storage, location: location, size: view.bounds.size)
    }
  }
#endif
