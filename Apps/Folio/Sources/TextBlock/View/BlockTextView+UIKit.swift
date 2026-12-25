#if canImport(UIKit)
  import FolioCore
  import ShadowDesignSystem
  import SwiftUI
  import UIKit

  /// The text of one block on iPhone and iPad: as high as its words, with every key that means something to the page handed to the controller.
  final class BlockTextView: UITextView, BlockTextSurface {
    private(set) weak var controller: BlockTextController?
    private let pageUndo = PageUndoManager.make()
    private static let floatingBarRoom: CGFloat = 560
    private var measured: CGSize?
    private var revealing: Task<Void, Never>?
    private(set) var usesPointer = false

    init(_ controller: BlockTextController) {
      self.controller = controller
      super.init(frame: .zero, textContainer: nil)
      isScrollEnabled = false
      backgroundColor = .clear
      textContainerInset = .zero
      textContainer.lineFragmentPadding = 0
      clipsToBounds = false
      contentInsetAdjustmentBehavior = .never
      allowsEditingTextAttributes = false
      dataDetectorTypes = []
      // The page moves blocks and takes files; text dragged by itself would leave a copy behind.
      textDragInteraction?.isEnabled = false
      if let drop = textDropInteraction { removeInteraction(drop) }
      // The words of a prediction are shown as if an input method were composing them, and then nothing typed before would be saved.
      inlinePredictionType = .no
      allowedWritingToolsResultOptions = [.plainText]
      let hover = UIHoverGestureRecognizer(target: self, action: #selector(hovered))
      hover.cancelsTouchesInView = false
      addGestureRecognizer(hover)
      setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    /// What depends on the block and can change while it is on screen.
    func configure(_ input: BlockTextController.Input) {
      pageUndo.page.undo = input.undo
      let isCode = input.theme.isCode
      if isEditable != input.isEditable { isEditable = input.isEditable }
      let accent = input.theme.color(.accent)
      if tintColor != accent { tintColor = accent }
      linkTextAttributes = [:]
      guard autocorrectionType != (isCode ? .no : .default) || smartQuotesType != (isCode ? .no : .default) else { return }
      autocorrectionType = isCode ? .no : .default
      autocapitalizationType = isCode ? .none : .sentences
      spellCheckingType = isCode ? .no : .default
      smartQuotesType = isCode ? .no : .default
      smartDashesType = isCode ? .no : .default
      smartInsertDeleteType = isCode ? .no : .default
      writingToolsBehavior = isCode ? .none : .default
      if isFirstResponder { reloadInputViews() }
    }

    // Surface

    var content: NSAttributedString { textStorage }
    var selectedUnits: Range<Int> { Range(selectedRange) ?? 0..<0 }
    var isComposing: Bool { markedTextRange != nil || isWritingToolsActive }
    var isInWindow: Bool { window != nil }
    var hasKeyboard: Bool { isFirstResponder }
    /// The dialogs cover the page here, so nothing else can have taken it.
    var isKeyboardFree: Bool { true }
    var width: CGFloat { bounds.width }
    var isRightToLeft: Bool { effectiveUserInterfaceLayoutDirection == .rightToLeft }

    func show(_ text: NSAttributedString, selecting units: Range<Int>) {
      inputDelegate?.selectionWillChange(self)
      inputDelegate?.textWillChange(self)
      textStorage.become(text)
      inputDelegate?.textDidChange(self)
      selectedRange = NSRange(units)
      inputDelegate?.selectionDidChange(self)
    }

    func place(_ units: Range<Int>) {
      let range = NSRange(units)
      if selectedRange != range { selectedRange = range }
    }

    func enter(_ words: String, over units: Range<Int>) {
      inputDelegate?.textWillChange(self)
      textStorage.replaceCharacters(in: NSRange(units), with: NSAttributedString(string: words, attributes: typingAttributes))
      inputDelegate?.textDidChange(self)
      selectedRange = NSRange(location: units.lowerBound + words.utf16.count, length: 0)
      controller?.textChanged()
    }

    func endComposing() { if markedTextRange != nil { unmarkText() } }
    func setTyping(_ attributes: [NSAttributedString.Key: Any]) { typingAttributes = attributes }
    func takeKeyboard() { becomeFirstResponder() }
    func dropKeyboard() { resignFirstResponder() }

    func caretRect(at unit: Int) -> CGRect { position(from: beginningOfDocument, offset: unit).map(caretRect(for:)) ?? .zero }

    func rects(of units: Range<Int>) -> [CGRect] {
      guard let start = position(from: beginningOfDocument, offset: units.lowerBound), let end = position(from: start, offset: units.count),
        let range = textRange(from: start, to: end)
      else {
        return []
      }
      return selectionRects(for: range).map(\.rect).filter { $0.width > 0 }
    }

    func unit(at point: CGPoint) -> Int { closestPosition(to: point).map { offset(from: beginningOfDocument, to: $0) } ?? 0 }

    /// Brings the caret back above the keyboard, once the page has given the text its new height.
    func revealCaret() {
      revealing?.cancel()
      revealing = Task { [weak self] in
        try? await Task.sleep(for: .milliseconds(30))
        guard let self, !Task.isCancelled, isFirstResponder, let scroll = enclosingScrollView else { return }
        let caret = caretRect.insetBy(dx: 0, dy: -Spacing.space4)
        scroll.scrollRectToVisible(convert(caret, to: scroll), animated: true)
      }
    }

    func sizeChanged() {
      measured = nil
      invalidateIntrinsicContentSize()
    }

    /// The height its words need at a width.
    func height(at width: CGFloat) -> CGFloat {
      if let measured, measured.width == width { return measured.height }
      let height = ceil(sizeThatFits(CGSize(width: width, height: .greatestFiniteMagnitude)).height)
      measured = CGSize(width: width, height: height)
      return height
    }

    var enclosingScrollView: UIScrollView? {
      var next = superview
      while let view = next, !(view is UIScrollView) { next = view.superview }
      return next as? UIScrollView
    }

    // The system's side

    override func didMoveToWindow() {
      super.didMoveToWindow()
      guard let window else {
        revealing?.cancel()
        return
      }
      // Asked for only once a menu opens, the guide might not have a frame yet.
      _ = window.keyboardLayoutGuide
      Task { controller?.settle() }
    }

    override var undoManager: UndoManager? { pageUndo }
    override var inputAccessoryView: UIView? {
      get { isEditable && !usesPointer ? TouchFormatBar.of(self)?.view : nil }
      set {}
    }

    override var accessibilityTraits: UIAccessibilityTraits {
      get { if case .heading = controller?.role { super.accessibilityTraits.union(.header) } else { super.accessibilityTraits } }
      set { super.accessibilityTraits = newValue }
    }

    override var accessibilityCustomActions: [UIAccessibilityCustomAction]? {
      get {
        controller?.spokenActions.map { action in
          UIAccessibilityCustomAction(name: action.name) { _ in
            action.perform()
            return true
          }
        }
      }
      set {}
    }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
      note(isPointer: touches.first?.type == .indirectPointer)
      super.touchesBegan(touches, with: event)
    }

    @objc private func hovered(_ recognizer: UIHoverGestureRecognizer) { if recognizer.state == .began { note(isPointer: true) } }

    /// The floating bar needs more room than a narrow window has, which keeps the bar at the keyboard.
    private func note(isPointer: Bool) {
      let isPointer = isPointer && (window?.bounds.width ?? 0) >= Self.floatingBarRoom
      guard isPointer != usesPointer else { return }
      usesPointer = isPointer
      if isFirstResponder { reloadInputViews() }
    }

    // Keys

    override var keyCommands: [UIKeyCommand]? {
      guard let controller, controller.isEditable, !isComposing else { return super.keyCommands }
      let commands = Self.keys.filter { key in controller.answers(key.key) }.map { key in
        let command = UIKeyCommand(input: key.input, modifierFlags: key.modifiers, action: #selector(pressed))
        command.wantsPriorityOverSystemBehavior = true
        return command
      }
      let link = UIKeyCommand(input: "k", modifierFlags: .command, action: #selector(askForLink))
      link.wantsPriorityOverSystemBehavior = true
      return (super.keyCommands ?? []) + commands + [link] + moves(controller)
    }

    /// The shortcuts of the Format menu, which would select text here. They still do where the block cannot move.
    private func moves(_ controller: BlockTextController) -> [UIKeyCommand] {
      let keys: [(input: String, command: EditorCommand, action: Selector)] = [
        (UIKeyCommand.inputUpArrow, .moveUp, #selector(moveBlockUp)), (UIKeyCommand.inputDownArrow, .moveDown, #selector(moveBlockDown)),
      ]
      return keys.filter { key in controller.input.commands?.canPerform(key.command) == true }.map { key in
        let command = UIKeyCommand(input: key.input, modifierFlags: [.command, .shift], action: key.action)
        command.wantsPriorityOverSystemBehavior = true
        return command
      }
    }

    private static let keys: [(input: String, modifiers: UIKeyModifierFlags, key: TextKey)] = [
      ("\r", .shift, .softReturn), ("\t", [], .tab), ("\t", .shift, .backtab), (UIKeyCommand.inputEscape, [], .escape), (UIKeyCommand.inputUpArrow, [], .up),
      (UIKeyCommand.inputDownArrow, [], .down), (UIKeyCommand.inputLeftArrow, [], .left), (UIKeyCommand.inputRightArrow, [], .right),
    ]

    /// Told by the number of the key, since the input string of a key command does not say which of the two Delete keys it means.
    override func pressesBegan(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
      let deletesForward = presses.compactMap(\.key).contains { key in
        key.keyCode == .keyboardDeleteForward || (key.keyCode == .keyboardD && key.modifierFlags.contains(.control))
      }
      if deletesForward, controller?.press(.deleteForward) == true { return }
      super.pressesBegan(presses, with: event)
    }

    @objc private func pressed(_ command: UIKeyCommand) {
      guard let key = Self.keys.first(where: { $0.input == command.input && $0.modifiers == command.modifierFlags })?.key else { return }
      controller?.press(key)
    }

    @objc private func askForLink() { controller?.run(.link) }
    @objc private func moveBlockUp() { controller?.run(.moveUp) }
    @objc private func moveBlockDown() { controller?.run(.moveDown) }

    override func deleteBackward() { if controller?.press(.backspace) != true { super.deleteBackward() } }
    override func selectAll(_ sender: Any?) { if controller?.press(.selectAll) != true { super.selectAll(sender) } }
    override func toggleBoldface(_ sender: Any?) { controller?.restyle(.toggle(.bold)) }
    override func toggleItalics(_ sender: Any?) { controller?.restyle(.toggle(.italic)) }
    override func toggleUnderline(_ sender: Any?) { controller?.restyle(.toggle(.underline)) }

    // The pasteboard

    override func canPerformAction(_ action: Selector, withSender sender: Any?) -> Bool {
      switch action {
      case #selector(paste(_:)), #selector(pasteAndMatchStyle(_:)): controller?.canPaste == true
      default: super.canPerformAction(action, withSender: sender)
      }
    }

    override func copy(_ sender: Any?) { controller?.copy() }
    override func cut(_ sender: Any?) { controller?.cut() }
    override func paste(_ sender: Any?) { controller?.paste(isPlain: false) }
    override func pasteAndMatchStyle(_ sender: Any?) { controller?.paste(isPlain: true) }

    override func unmarkText() {
      super.unmarkText()
      controller?.textChanged()
    }

    /// The text view's delegate, kept apart from it because a view that is its own delegate answers the system's private questions twice.
    final class Delegate: NSObject, UITextViewDelegate {
      func textViewDidBeginEditing(_ textView: UITextView) { controller(of: textView)?.focusChanged(true) }
      func textViewDidEndEditing(_ textView: UITextView) { controller(of: textView)?.focusChanged(false) }
      func textViewDidChange(_ textView: UITextView) { controller(of: textView)?.textChanged() }
      func textViewDidChangeSelection(_ textView: UITextView) { controller(of: textView)?.selectionChanged() }
      func textViewWritingToolsDidEnd(_ textView: UITextView) { controller(of: textView)?.textChanged() }

      func textView(_ textView: UITextView, writingToolsIgnoredRangesInEnclosingRange enclosingRange: NSRange) -> [NSValue] {
        MentionAttachment.ranges(in: textView.textStorage, enclosingRange).map { NSValue(range: $0) }
      }

      func textView(_ textView: UITextView, shouldChangeTextIn range: NSRange, replacementText text: String) -> Bool {
        guard let view = textView as? BlockTextView, let controller = view.controller, !view.isComposing else { return true }
        if text == "\n" { return !controller.press(.enter) }
        return text.isEmpty || controller.willType(text)
      }

      func textView(_ textView: UITextView, editMenuForTextIn range: NSRange, suggestedActions: [UIMenuElement]) -> UIMenu? {
        guard let controller = controller(of: textView), controller.isEditable, !controller.isCode, range.length > 0 else { return nil }
        return UIMenu(children: suggestedActions + EditMenu.elements(for: controller))
      }

      func textView(_ textView: UITextView, primaryActionFor textItem: UITextItem, defaultAction: UIAction) -> UIAction? {
        guard let controller = controller(of: textView), let item = controller.item(at: textItem.range.location) else { return nil }
        return UIAction { [weak controller] _ in
          guard let controller else { return }
          if controller.isEditable { controller.pick(item) } else { controller.follow(item.target, at: item.range) }
        }
      }

      func textView(_ textView: UITextView, menuConfigurationFor textItem: UITextItem, defaultMenu: UIMenu) -> UITextItem.MenuConfiguration? { nil }

      private func controller(of textView: UITextView) -> BlockTextController? { (textView as? BlockTextView)?.controller }
    }
  }

  /// What the system's menu over selected words offers besides copying and pasting.
  private enum EditMenu {
    static func elements(for controller: BlockTextController) -> [UIMenuElement] {
      let style = controller.selectionStyle
      let marks = FormatMark.allCases.map { mark in
        UIAction(title: String(localized: mark.title), image: UIImage(systemName: mark.systemImage), state: style.marks.contains(mark.marks) ? .on : .off) { [weak controller] _ in
          controller?.restyle(.toggle(mark.marks))
        }
      }
      let format = UIMenu(title: String(localized: "Format", table: "TextBlock"), image: UIImage(systemName: "bold.italic.underline"), children: marks)
      let link = UIAction(title: String(localized: LinkWords.title(isLink: style.isLink)), image: UIImage(systemName: "link")) { [weak controller] _ in controller?.openLinkEditor()
      }
      return [format, link]
    }
  }

  struct BlockTextRepresentable: UIViewRepresentable {
    let controller: BlockTextController
    let input: BlockTextController.Input
    let identifier: String

    func makeCoordinator() -> BlockTextView.Delegate { BlockTextView.Delegate() }

    func makeUIView(context: Context) -> BlockTextView {
      let view = BlockTextView(controller)
      view.accessibilityIdentifier = identifier
      view.configure(input)
      controller.attach(view, input)
      view.delegate = context.coordinator
      return view
    }

    func updateUIView(_ view: BlockTextView, context: Context) {
      view.configure(input)
      controller.update(input)
    }

    func sizeThatFits(_ proposal: ProposedViewSize, uiView view: BlockTextView, context: Context) -> CGSize? { size(for: proposal, now: view.width, view.height(at:)) }

    static func dismantleUIView(_ view: BlockTextView, coordinator: BlockTextView.Delegate) { view.controller?.detach(view) }
  }
#endif
