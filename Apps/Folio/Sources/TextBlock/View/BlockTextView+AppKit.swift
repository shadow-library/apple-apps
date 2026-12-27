#if canImport(AppKit) && !canImport(UIKit)
  import AppKit
  import FolioCore
  import ShadowDesignSystem
  import SwiftUI

  /// The text of one block on the Mac: as high as its words, with every key that means something to the page handed to the controller.
  final class BlockTextView: NSTextView, BlockTextSurface {
    private(set) weak var controller: BlockTextController?
    private let pageUndo = PageUndoManager.make()
    // The parts below refer to each other weakly.
    private let storage: NSTextContentStorage
    private let textLayout: NSTextLayoutManager
    private var lineHeight: CGFloat = 0
    private var measured: CGSize?
    private var revealing: Task<Void, Never>?
    private var isInserting = false
    private(set) var isTracking = false

    init(_ controller: BlockTextController) {
      self.controller = controller
      storage = NSTextContentStorage()
      textLayout = NSTextLayoutManager()
      let container = NSTextContainer(size: CGSize(width: 0, height: CGFloat.greatestFiniteMagnitude))
      container.widthTracksTextView = false
      container.lineFragmentPadding = 0
      textLayout.textContainer = container
      storage.addTextLayoutManager(textLayout)
      super.init(frame: .zero, textContainer: container)
      isVerticallyResizable = false
      isHorizontallyResizable = false
      textContainerInset = .zero
      drawsBackground = false
      isRichText = true
      importsGraphics = false
      allowsUndo = false
      usesFontPanel = false
      usesRuler = false
      usesFindPanel = false
      isAutomaticLinkDetectionEnabled = false
      isAutomaticDataDetectionEnabled = false
      displaysLinkToolTips = false
      linkTextAttributes = [:]
      // The words of a prediction are shown as if an input method were composing them, and then nothing typed before would be saved.
      inlinePredictionType = .no
      allowedWritingToolsResultOptions = [.plainText]
      unregisterDraggedTypes()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    /// What depends on the block and can change while it is on screen.
    func configure(_ input: BlockTextController.Input) {
      pageUndo.page.undo = input.undo
      let (theme, isCode) = (input.theme, input.theme.isCode)
      if isEditable != input.isEditable { isEditable = input.isEditable }
      insertionPointColor = theme.color(.accent)
      lineHeight = ceil(theme.font.ascender - theme.font.descender + theme.font.leading)
      isContinuousSpellCheckingEnabled = !isCode
      isAutomaticSpellingCorrectionEnabled = !isCode && NSSpellChecker.isAutomaticSpellingCorrectionEnabled
      isAutomaticTextReplacementEnabled = !isCode && NSSpellChecker.isAutomaticTextReplacementEnabled
      isAutomaticQuoteSubstitutionEnabled = !isCode && NSSpellChecker.isAutomaticQuoteSubstitutionEnabled
      isAutomaticDashSubstitutionEnabled = !isCode && NSSpellChecker.isAutomaticDashSubstitutionEnabled
      smartInsertDeleteEnabled = !isCode
      writingToolsBehavior = isCode ? .none : .default
    }

    // Surface

    var content: NSAttributedString { attributedString() }
    var selectedUnits: Range<Int> { Range(selectedRange()) ?? 0..<0 }
    var isComposing: Bool { hasMarkedText() || isWritingToolsActive }
    var isInWindow: Bool { window != nil }
    var hasKeyboard: Bool { window?.firstResponder === self }
    var isKeyboardFree: Bool { hasKeyboard || window?.firstResponder === window }
    var usesPointer: Bool { true }
    var width: CGFloat { bounds.width }
    var isRightToLeft: Bool { userInterfaceLayoutDirection == .rightToLeft }

    func show(_ text: NSAttributedString, selecting units: Range<Int>) {
      textStorage?.become(text)
      setSelectedRange(NSRange(units))
    }

    func place(_ units: Range<Int>) {
      let range = NSRange(units)
      if selectedRange() != range { setSelectedRange(range) }
    }

    func enter(_ words: String, over units: Range<Int>) {
      textStorage?.replaceCharacters(in: NSRange(units), with: NSAttributedString(string: words, attributes: typingAttributes))
      setSelectedRange(NSRange(location: units.lowerBound + words.utf16.count, length: 0))
      controller?.textChanged()
    }

    func endComposing() { if hasMarkedText() { unmarkText() } }
    func setTyping(_ attributes: [NSAttributedString.Key: Any]) { typingAttributes = attributes }
    func takeKeyboard() { window?.makeFirstResponder(self) }
    func dropKeyboard() { window?.makeFirstResponder(nil) }

    func caretRect(at unit: Int) -> CGRect {
      if let place = textLayout.location(textLayout.documentRange.location, offsetBy: unit), let found = segments(in: NSTextRange(location: place), type: .standard).first {
        return CGRect(x: found.minX, y: found.minY, width: 1, height: found.height)
      }
      // The empty line at the end belongs to no words.
      return CGRect(x: isRightToLeft ? width : 0, y: max(height(at: width) - lineHeight, 0), width: 1, height: lineHeight)
    }

    func rects(of units: Range<Int>) -> [CGRect] {
      guard let start = textLayout.location(textLayout.documentRange.location, offsetBy: units.lowerBound), let end = textLayout.location(start, offsetBy: units.count),
        let range = NSTextRange(location: start, end: end)
      else {
        return []
      }
      return segments(in: range, type: .highlight).filter { $0.width > 0 }
    }

    func unit(at point: CGPoint) -> Int { characterIndexForInsertion(at: point) }

    /// Brings the caret back into sight, once the page has given the text its new height.
    func revealCaret() {
      revealing?.cancel()
      revealing = Task { [weak self] in
        try? await Task.sleep(for: .milliseconds(30))
        guard let self, !Task.isCancelled, hasKeyboard else { return }
        scrollToVisible(caretRect.insetBy(dx: 0, dy: -Spacing.space4))
      }
    }

    func sizeChanged() {
      measured = nil
      invalidateIntrinsicContentSize()
    }

    /// The height its words need at a width. Another width than its own is asked of a copy, since its own layout is what the owner sees and types in.
    func height(at width: CGFloat) -> CGFloat {
      if let measured, measured.width == width { return measured.height }
      // Without words its width does not matter, and only its own layout knows the style that is typed in.
      let isOwn = content.length == 0 || textLayout.textContainer?.size.width == width
      let height = max(ceil(isOwn ? Self.end(of: textLayout) : endOfCopy(at: width)), lineHeight)
      measured = CGSize(width: width, height: height)
      return height
    }

    private func endOfCopy(at width: CGFloat) -> CGFloat {
      let (words, layout) = (NSTextContentStorage(), NSTextLayoutManager())
      let container = NSTextContainer(size: CGSize(width: width, height: .greatestFiniteMagnitude))
      container.lineFragmentPadding = 0
      layout.textContainer = container
      layout.usesFontLeading = textLayout.usesFontLeading
      layout.usesHyphenation = textLayout.usesHyphenation
      words.addTextLayoutManager(layout)
      words.attributedString = NSAttributedString(attributedString: attributedString())
      // A layout holds its words only weakly.
      return withExtendedLifetime(words) { Self.end(of: layout) }
    }

    private static func end(of layout: NSTextLayoutManager) -> CGFloat {
      layout.ensureLayout(for: layout.documentRange)
      var end: CGFloat = 0
      layout.enumerateTextLayoutFragments(from: layout.documentRange.endLocation, options: [.reverse, .ensuresLayout, .ensuresExtraLineFragment]) { fragment in
        end = fragment.layoutFragmentFrame.maxY
        return false
      }
      return end
    }

    private func segments(in range: NSTextRange, type: NSTextLayoutManager.SegmentType) -> [CGRect] {
      var found = [CGRect]()
      // What is above would only be guessed.
      textLayout.ensureLayout(for: NSTextRange(location: textLayout.documentRange.location, end: range.endLocation) ?? range)
      textLayout.enumerateTextSegments(in: range, type: type, options: [.rangeNotRequired]) { _, frame, _, _ in
        found.append(frame)
        return true
      }
      return found
    }

    /// Only for a change of its own size.
    private func setContainerWidth(_ width: CGFloat) {
      guard let container = textLayout.textContainer, container.size.width != width else { return }
      container.size = CGSize(width: width, height: .greatestFiniteMagnitude)
      // Nothing promises that the size alone wraps lines anew that are laid out already.
      textLayout.invalidateLayout(for: textLayout.documentRange)
      // By itself it lays out only what the window shows and guesses the rest, so that long texts would end somewhere else than their height says.
      if width > 0 { textLayout.ensureLayout(for: textLayout.documentRange) }
      needsLayout = true
    }

    // The system's side

    override var undoManager: UndoManager? { pageUndo }
    override var acceptableDragTypes: [NSPasteboard.PasteboardType] { [] }

    override func setFrameSize(_ newSize: NSSize) {
      super.setFrameSize(newSize)
      setContainerWidth(newSize.width)
    }

    override func viewDidMoveToWindow() {
      super.viewDidMoveToWindow()
      guard window != nil else {
        revealing?.cancel()
        return
      }
      Task { controller?.settle() }
    }

    /// The page moves blocks and takes files; text dragged by itself would leave a copy behind.
    override func dragSelection(with event: NSEvent, offset mouseOffset: NSSize, slideBack: Bool) -> Bool { false }

    override func becomeFirstResponder() -> Bool {
      let accepted = super.becomeFirstResponder()
      if accepted { controller?.focusChanged(true) }
      return accepted
    }

    override func resignFirstResponder() -> Bool {
      let accepted = super.resignFirstResponder()
      if accepted {
        controller?.focusChanged(false)
        // Its selection would stay on the page beside that of the next text. Until the window has let go of it, a change of it would draw the caret again.
        if selectedRange().length > 0 {
          Task {
            guard !hasKeyboard else { return }
            setSelectedRange(NSRange(location: selectedRange().upperBound, length: 0))
          }
        }
      }
      return accepted
    }

    override func setSelectedRanges(_ ranges: [NSValue], affinity: NSSelectionAffinity, stillSelecting stillSelectingFlag: Bool) {
      super.setSelectedRanges(ranges, affinity: affinity, stillSelecting: stillSelectingFlag)
      isTracking = stillSelectingFlag
      if !stillSelectingFlag { controller?.selectionChanged() }
    }

    override func didChangeText() {
      super.didChangeText()
      controller?.textChanged()
    }

    override func insertText(_ string: Any, replacementRange: NSRange) {
      let words = (string as? NSAttributedString)?.string ?? string as? String ?? ""
      guard controller?.willType(words) != false else { return }
      isInserting = true
      super.insertText(string, replacementRange: replacementRange)
      isInserting = false
    }

    override func unmarkText() {
      super.unmarkText()
      // While words are put in, the text is still half changed.
      if !isInserting { controller?.textChanged() }
    }

    override func accessibilityCustomActions() -> [NSAccessibilityCustomAction]? {
      controller?.spokenActions.map { action in
        NSAccessibilityCustomAction(name: action.name) {
          action.perform()
          return true
        }
      }
    }

    // Keys

    override func doCommand(by selector: Selector) {
      if let key = Self.key(for: selector), controller?.press(key) == true { return }
      super.doCommand(by: selector)
    }

    private static func key(for selector: Selector) -> TextKey? {
      let event = NSApp.currentEvent
      return switch selector {
      case #selector(insertNewline(_:)): event?.modifierFlags.contains(.shift) == true ? .softReturn : .enter
      case #selector(insertLineBreak(_:)), #selector(insertNewlineIgnoringFieldEditor(_:)): .softReturn
      case #selector(insertTab(_:)): .tab
      case #selector(insertBacktab(_:)): .backtab
      case #selector(cancelOperation(_:)): .escape
      // Escape asks a text view for completions, as F5 does.
      case #selector(complete(_:)): event?.keyCode == escapeKey ? .escape : nil
      case #selector(moveUp(_:)): .up
      case #selector(moveDown(_:)): .down
      case #selector(moveLeft(_:)): .left
      case #selector(moveRight(_:)): .right
      case #selector(deleteBackward(_:)), #selector(deleteWordBackward(_:)), #selector(deleteToBeginningOfLine(_:)): .backspace
      case #selector(deleteForward(_:)), #selector(deleteWordForward(_:)), #selector(deleteToEndOfParagraph(_:)): .deleteForward
      default: nil
      }
    }

    private static let escapeKey: UInt16 = 53

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
      let modifiers = event.modifierFlags.intersection([.command, .shift, .option, .control])
      if hasKeyboard, isEditable, modifiers == .command, event.charactersIgnoringModifiers == "k" {
        controller?.run(.link)
        return true
      }
      return super.performKeyEquivalent(with: event)
    }

    override func selectAll(_ sender: Any?) { if controller?.press(.selectAll) != true { super.selectAll(sender) } }

    // The pointer

    override func mouseDown(with event: NSEvent) {
      let point = convert(event.locationInWindow, from: nil)
      if event.modifierFlags.contains(.command), let item = item(at: point) {
        controller?.follow(item.target, at: item.range)
        return
      }
      super.mouseDown(with: event)
      // It returns once the button is up again.
      guard event.clickCount == 1, !event.modifierFlags.contains(.shift), selectedRange().length == 0, let item = item(at: point) else { return }
      if !isEditable { controller?.follow(item.target, at: item.range) } else if item.target.isMention { controller?.pick(item) }
    }

    private func item(at point: CGPoint) -> InlineItem? {
      controller?.items.first { entry in rects(of: entry.units).contains { $0.contains(point) } }?.item
    }

    override func menu(for event: NSEvent) -> NSMenu? {
      guard let menu = super.menu(for: event) else { return nil }
      for entry in menu.items where entry.submenu?.items.contains(where: { $0.action.map(Self.unwanted.contains) == true }) == true { menu.removeItem(entry) }
      guard let controller else { return menu }
      let entries = ContextMenu.items(for: controller, at: item(at: convert(event.locationInWindow, from: nil)))
      for entry in (entries.isEmpty ? [] : entries + [.separator()]).reversed() { menu.insertItem(entry, at: 0) }
      return menu
    }

    /// Fonts and text running sideways, which a page has no place for.
    private static let unwanted: Set<Selector> = [#selector(NSFontManager.orderFrontFontPanel(_:)), #selector(NSTextView.changeLayoutOrientation(_:))]

    // The pasteboard

    override func validateUserInterfaceItem(_ item: any NSValidatedUserInterfaceItem) -> Bool {
      switch item.action {
      case #selector(paste(_:)), #selector(pasteAsPlainText(_:)), #selector(pasteAsRichText(_:)): controller?.canPaste == true
      default: super.validateUserInterfaceItem(item)
      }
    }

    override func copy(_ sender: Any?) { controller?.copy() }
    override func cut(_ sender: Any?) { controller?.cut() }
    override func paste(_ sender: Any?) { controller?.paste(isPlain: false) }
    override func pasteAsRichText(_ sender: Any?) { controller?.paste(isPlain: false) }
    override func pasteAsPlainText(_ sender: Any?) { controller?.paste(isPlain: true) }

    /// Kept apart from the view, which would answer the system's private questions twice as its own delegate.
    final class Delegate: NSObject, NSTextViewDelegate {
      func textViewWritingToolsDidEnd(_ textView: NSTextView) { (textView as? BlockTextView)?.controller?.textChanged() }

      func textView(_ textView: NSTextView, writingToolsIgnoredRangesInEnclosingRange enclosingRange: NSRange) -> [NSValue] {
        MentionAttachment.ranges(in: textView.attributedString(), enclosingRange).map { NSValue(range: $0) }
      }
    }
  }

  /// What a click with the other button offers before the system's own lines.
  private enum ContextMenu {
    static func items(for controller: BlockTextController, at item: InlineItem?) -> [NSMenuItem] {
      if let item {
        return LinkAction.offered(for: item, by: controller).map { action in
          MenuAction.item(action.title(for: item.target), action.systemImage) { [weak controller] in controller?.perform(action, on: item) }
        }
      }
      guard controller.isEditable, !controller.isCode, !controller.selection.isEmpty else { return [] }
      return [MenuAction.item(LinkWords.title(isLink: controller.selectionStyle.isLink), "link") { [weak controller] in controller?.openLinkEditor() }]
    }
  }

  /// What a menu item does. The item keeps its target only weakly, so it carries it as what it represents too.
  private final class MenuAction: NSObject {
    private let perform: () -> Void

    private init(_ perform: @escaping () -> Void) {
      self.perform = perform
    }

    static func item(_ title: LocalizedStringResource, _ systemImage: String, perform: @escaping () -> Void) -> NSMenuItem {
      let action = MenuAction(perform)
      let item = NSMenuItem(title: String(localized: title), action: #selector(MenuAction.run), keyEquivalent: "")
      item.target = action
      item.representedObject = action
      item.image = NSImage(systemSymbolName: systemImage, accessibilityDescription: nil)
      return item
    }

    @objc private func run() { perform() }
  }

  struct BlockTextRepresentable: NSViewRepresentable {
    let controller: BlockTextController
    let input: BlockTextController.Input
    let identifier: String

    func makeCoordinator() -> BlockTextView.Delegate { BlockTextView.Delegate() }

    func makeNSView(context: Context) -> BlockTextView {
      let view = BlockTextView(controller)
      view.setAccessibilityIdentifier(identifier)
      view.configure(input)
      controller.attach(view, input)
      view.delegate = context.coordinator
      return view
    }

    func updateNSView(_ view: BlockTextView, context: Context) {
      view.configure(input)
      controller.update(input)
    }

    func sizeThatFits(_ proposal: ProposedViewSize, nsView view: BlockTextView, context: Context) -> CGSize? { size(for: proposal, now: view.width, view.height(at:)) }

    static func dismantleNSView(_ view: BlockTextView, coordinator: BlockTextView.Delegate) { view.controller?.detach(view) }
  }
#endif
