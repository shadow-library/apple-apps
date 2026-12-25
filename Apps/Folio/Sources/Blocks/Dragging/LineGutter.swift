import FolioCore
import ShadowDesignSystem
import SwiftUI

/// Beside a line: the button that adds a block after it and the handle that moves it and opens its menu.
struct LineGutter: View {
  let context: BlockContext
  let id: BlockID
  let name: String
  let width: CGFloat
  let height: CGFloat
  /// At the far side of the gutter, without the insert button.
  let isOutside: Bool

  var body: some View {
    HStack(spacing: 0) {
      if width >= BlockMeasure.gutter, !isOutside {
        InsertMenu(context: context, identifier: BlocksAccessibilityID.part(.insert, id), anchor: .block(id)) {
          Image(systemName: "plus").font(.system(size: 13, weight: .medium)).foregroundStyle(ShadowColor.textTertiary).frame(width: 24, height: height).contentShape(Rectangle())
        }
      }
      BlockHandle(context: context, id: id, name: name).frame(width: ShadowDensity.current == .touch ? 28 : 24, height: height)
      if isOutside { Spacer(minLength: 0) }
    }
    .frame(width: width, alignment: isOutside ? .leading : .trailing)
  }
}

/// The six dots of a handle.
struct GripDots: View {
  var body: some View {
    HStack(spacing: 2.5) {
      ForEach(0..<2, id: \.self) { _ in VStack(spacing: 2.5) { ForEach(0..<3, id: \.self) { _ in Circle().frame(width: 2.5, height: 2.5) } } }
    }
    .foregroundStyle(ShadowColor.textTertiary)
  }
}

struct BlockHandle: View {
  let context: BlockContext
  let id: BlockID
  let name: String
  @State private var isHovered = false

  var body: some View {
    GripDots()
      .frame(maxWidth: .infinity, maxHeight: .infinity)
      .background { if isHovered { RoundedRectangle(cornerRadius: Radius.sm, style: .continuous).fill(ShadowColor.bgHover).padding(.vertical, Spacing.space05) } }
      .accessibilityHidden(true)
      .overlay { HandleView(context: context, id: id, name: name) }
      .onHover { isHovered = $0 }
      .help(Text("Drag to move. Click for the menu.", tableName: "Blocks"))
  }
}

#if os(macOS)
  import AppKit

  struct HandleView: NSViewRepresentable {
    let context: BlockContext
    let id: BlockID
    let name: String

    func makeNSView(context: Context) -> HandleNSView { HandleNSView() }

    func updateNSView(_ view: HandleNSView, context: Context) {
      view.block = self.context
      view.id = id
      view.setAccessibilityLabel(String(localized: "Options for \(name)", table: "Blocks"))
      view.setAccessibilityIdentifier(BlocksAccessibilityID.part(.handle, id))
    }
  }

  /// Tells a click from the start of a drag, and says when the drag is over, wherever it ended.
  final class HandleNSView: NSView, NSDraggingSource {
    var block: BlockContext?
    var id: BlockID?
    private var pressed: NSEvent?
    private var drag: UUID?

    override init(frame: NSRect) {
      super.init(frame: frame)
      setAccessibilityElement(true)
      setAccessibilityRole(.menuButton)
    }

    required init?(coder: NSCoder) {
      super.init(coder: coder)
    }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override var mouseDownCanMoveWindow: Bool { false }
    override func mouseDown(with event: NSEvent) { pressed = event }

    override func mouseUp(with event: NSEvent) {
      guard pressed != nil, let block, let id else { return }
      pressed = nil
      let flags = event.modifierFlags
      if flags.contains(.shift) { return block.choose(id, extending: true) }
      if flags.contains(.command) { return block.choose(id, toggling: true) }
      openMenu()
    }

    override func rightMouseDown(with event: NSEvent) { openMenu() }

    override func mouseDragged(with event: NSEvent) {
      guard let pressed, drag == nil else { return }
      let (from, to) = (pressed.locationInWindow, event.locationInWindow)
      guard hypot(to.x - from.x, to.y - from.y) > 3 else { return }
      self.pressed = nil
      begin(with: event)
    }

    override func accessibilityPerformPress() -> Bool {
      openMenu()
      return true
    }

    override func accessibilityPerformShowMenu() -> Bool { accessibilityPerformPress() }

    private func openMenu() {
      guard let block, let id else { return }
      if block.targets(at: id) == [id] { block.choose(id) } else { block.model.activate(block.view) }
      let menu = NSHostingMenu(rootView: BlockMenuContent(context: block, id: id))
      _ = menu.popUp(positioning: nil, at: NSPoint(x: 0, y: isFlipped ? bounds.maxY : 0), in: self)
    }

    private func begin(with event: NSEvent) {
      guard let block, let id else { return }
      let ids = block.model.dragged(from: id, in: block.view)
      guard !ids.isEmpty else { return }
      let started = BlockDrags.shared.begin(ids, of: block.model, from: self)
      drag = started.id
      let item = NSPasteboardItem()
      item.setString(started.id.uuidString, forType: NSPasteboard.PasteboardType(BlockDrags.marker))
      for part in block.representations(of: ids) { item.setData(part.data, forType: NSPasteboard.PasteboardType(part.type)) }
      let dragged = NSDraggingItem(pasteboardWriter: item)
      let renderer = ImageRenderer(
        content: block.dragLabel(for: ids).environment(\.colorScheme, effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? .dark : .light))
      renderer.scale = window?.backingScaleFactor ?? 2
      let image = renderer.nsImage
      let size = image?.size ?? NSSize(width: 40, height: 20)
      dragged.setDraggingFrame(NSRect(x: bounds.midX, y: bounds.midY - size.height / 2, width: size.width, height: size.height), contents: image)
      beginDraggingSession(with: [dragged], event: event, source: self)
    }

    func draggingSession(_ session: NSDraggingSession, sourceOperationMaskFor context: NSDraggingContext) -> NSDragOperation {
      context == .withinApplication ? [.move, .copy] : .copy
    }

    func draggingSession(_ session: NSDraggingSession, endedAt screenPoint: NSPoint, operation: NSDragOperation) {
      BlockDrags.shared.end(drag)
      drag = nil
      block?.surface.show(drop: nil)
    }
  }
#else
  import UIKit

  struct HandleView: UIViewRepresentable {
    let context: BlockContext
    let id: BlockID
    let name: String

    func makeUIView(context: Context) -> HandleUIView { HandleUIView() }

    func updateUIView(_ view: HandleUIView, context: Context) {
      view.block = self.context
      view.id = id
      view.isAccessibilityElement = true
      view.accessibilityTraits = .button
      view.accessibilityLabel = String(localized: "Options for \(name)", table: "Blocks")
      view.accessibilityHint = String(localized: "Selects the block. Touch and hold for its menu.", table: "Blocks")
      view.accessibilityIdentifier = BlocksAccessibilityID.part(.handle, id)
    }
  }

  /// Over a line while blocks are being chosen: a tap takes it in or out, and holding it drags everything chosen.
  struct SelectCatcher: UIViewRepresentable {
    let context: BlockContext
    let id: BlockID

    func makeUIView(context: Context) -> HandleUIView {
      let view = HandleUIView()
      view.isChoosing = true
      return view
    }

    func updateUIView(_ view: HandleUIView, context: Context) {
      let block = self.context.model.block(id)
      view.block = self.context
      view.id = id
      view.isAccessibilityElement = true
      view.accessibilityTraits = block?.isSelected == true ? [.button, .selected] : .button
      let words = self.context.tree.text(at: .text(id))?.plain ?? ""
      view.accessibilityLabel = words.isEmpty ? BlockNames.title(of: self.context.tree[id]) : words
      view.accessibilityIdentifier = BlocksAccessibilityID.part(.select, id)
    }
  }

  /// A tap chooses the block, holding opens its menu, and moving on from there drags it, on iPhone too.
  final class HandleUIView: UIView, UIDragInteractionDelegate, UIContextMenuInteractionDelegate {
    var block: BlockContext?
    var id: BlockID?
    var isChoosing = false
    private var drag: UUID?
    /// The one `drag` was begun for.
    private weak var session: (any UIDragSession)?

    override init(frame: CGRect) {
      super.init(frame: frame)
      addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(tapped)))
      addInteraction(UIContextMenuInteraction(delegate: self))
      let interaction = UIDragInteraction(delegate: self)
      interaction.isEnabled = true
      addInteraction(interaction)
    }

    required init?(coder: NSCoder) {
      super.init(coder: coder)
    }

    @objc private func tapped(_ recognizer: UITapGestureRecognizer) {
      let flags = recognizer.modifierFlags
      choose(extending: flags.contains(.shift))
    }

    override func accessibilityActivate() -> Bool {
      choose(extending: false)
      return true
    }

    private func choose(extending: Bool) {
      guard let block, let id else { return }
      block.choose(id, extending: extending, toggling: isChoosing)
      block.surface.isSelecting = true
    }

    // The menu

    func contextMenuInteraction(_ interaction: UIContextMenuInteraction, configurationForMenuAtLocation location: CGPoint) -> UIContextMenuConfiguration? {
      guard let block, let id else { return nil }
      return UIContextMenuConfiguration(identifier: nil, previewProvider: nil) { _ in
        if block.targets(at: id) == [id] { block.choose(id) }
        return BlockMenu(context: block, id: id).uiMenu
      }
    }

    func contextMenuInteraction(
      _ interaction: UIContextMenuInteraction, configuration: UIContextMenuConfiguration, highlightPreviewForItemWithIdentifier identifier: any NSCopying
    ) -> UITargetedPreview? {
      guard let (view, target) = lifted() else { return nil }
      let parameters = UIPreviewParameters()
      parameters.backgroundColor = .clear
      return UITargetedPreview(view: view, parameters: parameters, target: target)
    }

    /// The block's first words, which rise from the handle; the handle itself is only a place to touch.
    private func lifted() -> (view: UIView, target: UIPreviewTarget)? {
      guard let block, let id, window != nil, let image = picture(of: block.targets(at: id)) else { return nil }
      let view = UIImageView(image: image)
      let half = image.size.width / 2
      let x = effectiveUserInterfaceLayoutDirection == .rightToLeft ? bounds.maxX - half : bounds.minX + half
      return (view, UIPreviewTarget(container: self, center: CGPoint(x: x, y: bounds.midY)))
    }

    private func picture(of ids: [BlockID]) -> UIImage? {
      guard let block else { return nil }
      let renderer = ImageRenderer(content: block.dragLabel(for: ids).environment(\.colorScheme, traitCollection.userInterfaceStyle == .dark ? .dark : .light))
      renderer.scale = max(traitCollection.displayScale, 1)
      return renderer.uiImage
    }

    // Dragging

    func dragInteraction(_ interaction: UIDragInteraction, itemsForBeginning session: any UIDragSession) -> [UIDragItem] {
      guard let block, let id, block.isEditable else { return [] }
      let ids = block.targets(at: id)
      let item = UIDragItem(itemProvider: BlockPasteboard.provider(of: block.representations(of: ids)))
      let image = picture(of: ids)
      item.previewProvider = {
        let parameters = UIDragPreviewParameters()
        parameters.backgroundColor = .clear
        return UIDragPreview(view: UIImageView(image: image), parameters: parameters)
      }
      return [item]
    }

    func dragInteraction(_ interaction: UIDragInteraction, previewForLifting item: UIDragItem, session: any UIDragSession) -> UITargetedDragPreview? {
      guard let (view, target) = lifted() else { return nil }
      let parameters = UIDragPreviewParameters()
      parameters.backgroundColor = .clear
      return UITargetedDragPreview(view: view, parameters: parameters, target: target)
    }

    /// Not before the owner moves the blocks: the system also begins a session without a finger, when Apple Intelligence is asked from the menu.
    func dragInteraction(_ interaction: UIDragInteraction, sessionDidMove session: any UIDragSession) {
      guard session !== self.session, let block, let id else { return }
      self.session = session
      let started = BlockDrags.shared.begin(block.model.dragged(from: id, in: block.view), of: block.model, from: self)
      drag = started.id
      var parent = superview
      while let view = parent, !(view is UIScrollView) { parent = view.superview }
      Task { [weak session, weak page = parent as? UIScrollView] in
        while BlockDrags.shared.current?.id == started.id, Self.follow(session, in: page) { try? await Task.sleep(for: .milliseconds(16)) }
        BlockDrags.shared.end(started.id)
      }
    }

    /// Scrolls the page while the blocks are held near its upper or lower edge, since a page is longer than its window. False once the session is gone.
    private static func follow(_ session: (any UIDragSession)?, in page: UIScrollView?) -> Bool {
      guard let session else { return false }
      guard let page else { return true }
      let seen = page.bounds.inset(by: page.adjustedContentInset)
      let point = session.location(in: page)
      guard point.x >= seen.minX, point.x <= seen.maxX, point.y >= page.bounds.minY, point.y <= page.bounds.maxY else { return true }
      let lowest = -page.adjustedContentInset.top
      let highest = max(page.contentSize.height - page.bounds.height + page.adjustedContentInset.bottom, lowest)
      let goal = min(max(page.contentOffset.y + DragScrolling.step(at: point.y - seen.minY, height: seen.height) / 2, lowest), highest)
      if goal != page.contentOffset.y { page.contentOffset.y = goal }
      return true
    }

    func dragInteraction(_ interaction: UIDragInteraction, session: any UIDragSession, didEndWith operation: UIDropOperation) {
      // Without a drag of its own it would end whichever is going on.
      if let drag { BlockDrags.shared.end(drag) }
      drag = nil
      block?.surface.show(drop: nil)
    }
  }
#endif
