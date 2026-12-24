import FolioCore
import SwiftUI

/// Takes the keyboard while whole blocks are selected, since no text view has it then. It lies unseen behind the page.
struct BlockKeyCatcher: View {
  let context: BlockContext

  var body: some View {
    KeyView(context: context, wantsKeys: wantsKeys)
      .frame(width: 1, height: 1)
      .accessibilityHidden(true)
  }

  private var wantsKeys: Bool {
    guard case .blocks = context.model.selection else { return false }
    return context.model.activeView == context.view && context.surface.sheet == nil
  }
}

#if os(macOS)
  import AppKit

  private struct KeyView: NSViewRepresentable {
    let context: BlockContext
    let wantsKeys: Bool

    func makeNSView(context: Context) -> BlockKeyNSView { BlockKeyNSView() }

    func updateNSView(_ view: BlockKeyNSView, context: Context) {
      view.block = self.context
      view.pageUndo.page.model = self.context.model
      view.setWantsKeys(wantsKeys)
    }
  }

  final class BlockKeyNSView: NSView, NSMenuItemValidation {
    var block: BlockContext?
    let pageUndo = BlockUndoManager.make()
    private var wantsKeys = false

    override var acceptsFirstResponder: Bool { wantsKeys }
    override var undoManager: UndoManager? { pageUndo }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    func setWantsKeys(_ wants: Bool) {
      let changed = wants != wantsKeys
      wantsKeys = wants
      guard changed || (wants && window?.firstResponder !== self) else { return }
      // The window does not take a new responder while SwiftUI is still laying the page out.
      Task { [weak self] in self?.settle() }
    }

    private func settle() {
      guard let window else { return }
      if wantsKeys, window.firstResponder !== self {
        _ = window.makeFirstResponder(self)
      } else if !wantsKeys, window.firstResponder === self {
        _ = window.makeFirstResponder(nil)
      }
    }

    override func viewDidMoveToWindow() {
      super.viewDidMoveToWindow()
      if window != nil, wantsKeys { Task { [weak self] in self?.settle() } }
    }

    override func keyDown(with event: NSEvent) {
      guard let block, let press = Self.press(for: event), block.press(press) else { return super.keyDown(with: event) }
    }

    private static func press(for event: NSEvent) -> BlockKeyPress? {
      let flags = event.modifierFlags
      guard !flags.contains(.control), let key = key(for: event) else { return nil }
      if flags.contains(.command), key != .up, key != .down { return nil }
      return BlockKeyPress(key: key, isExtending: flags.contains(.shift), isToEnd: flags.contains(.command))
    }

    private static func key(for event: NSEvent) -> BlockKeyPress.Key? {
      if let special = event.specialKey {
        switch special {
        case .upArrow: return .up
        case .downArrow: return .down
        case .leftArrow: return .left
        case .rightArrow: return .right
        case .pageUp: return .pageUp
        case .pageDown: return .pageDown
        case .home: return .home
        case .end: return .end
        case .carriageReturn, .enter, .newline: return .enter
        case .tab, .backTab: return .tab
        case .delete, .deleteForward, .backspace: return .delete
        default: return nil
        }
      }
      switch event.charactersIgnoringModifiers {
      case "\u{1B}": return .escape
      case " ": return .space
      default: return nil
      }
    }

    // The Edit menu

    @objc func copy(_ sender: Any?) { block?.copySelection() }
    @objc func cut(_ sender: Any?) { block?.cutSelection() }
    @objc func paste(_ sender: Any?) { block?.pasteAtSelection() }
    @objc func delete(_ sender: Any?) { block?.deleteSelection() }
    override func selectAll(_ sender: Any?) { block?.selectEverything() }

    func validateMenuItem(_ item: NSMenuItem) -> Bool {
      switch item.action {
      case #selector(cut(_:)), #selector(delete(_:)): block?.isEditable ?? false
      case #selector(paste(_:)): block?.isEditable == true && BlockPasteboard.hasContent
      default: true
      }
    }
  }
#else
  import UIKit

  private struct KeyView: UIViewRepresentable {
    let context: BlockContext
    let wantsKeys: Bool

    func makeUIView(context: Context) -> BlockKeyUIView { BlockKeyUIView() }

    func updateUIView(_ view: BlockKeyUIView, context: Context) {
      view.block = self.context
      view.pageUndo.page.model = self.context.model
      view.setWantsKeys(wantsKeys)
    }
  }

  final class BlockKeyUIView: UIView {
    var block: BlockContext?
    let pageUndo = BlockUndoManager.make()
    private var wantsKeys = false

    override var canBecomeFirstResponder: Bool { wantsKeys }
    override var undoManager: UndoManager? { pageUndo }
    override func point(inside point: CGPoint, with event: UIEvent?) -> Bool { false }

    func setWantsKeys(_ wants: Bool) {
      let changed = wants != wantsKeys
      wantsKeys = wants
      guard changed || (wants && !isFirstResponder) else { return }
      Task { [weak self] in self?.settle() }
    }

    private func settle() {
      guard window != nil else { return }
      if wantsKeys, !isFirstResponder { becomeFirstResponder() } else if !wantsKeys, isFirstResponder { resignFirstResponder() }
    }

    override func didMoveToWindow() {
      super.didMoveToWindow()
      if window != nil, wantsKeys { Task { [weak self] in self?.settle() } }
    }

    private static let keys: [(input: String, key: BlockKeyPress.Key, flags: [UIKeyModifierFlags])] = [
      (UIKeyCommand.inputUpArrow, .up, [[], .shift, .command, [.command, .shift]]), (UIKeyCommand.inputDownArrow, .down, [[], .shift, .command, [.command, .shift]]),
      (UIKeyCommand.inputLeftArrow, .left, [[]]), (UIKeyCommand.inputRightArrow, .right, [[]]), (UIKeyCommand.inputPageUp, .pageUp, [[], .shift]),
      (UIKeyCommand.inputPageDown, .pageDown, [[], .shift]), (UIKeyCommand.inputHome, .home, [[], .shift]), (UIKeyCommand.inputEnd, .end, [[], .shift]), ("\r", .enter, [[]]),
      (UIKeyCommand.inputEscape, .escape, [[]]), ("\t", .tab, [[], .shift]), ("\u{8}", .delete, [[]]), (UIKeyCommand.inputDelete, .delete, [[]]), (" ", .space, [[]]),
    ]

    override var keyCommands: [UIKeyCommand]? {
      Self.keys.flatMap { entry in
        entry.flags.map { flags in
          let command = UIKeyCommand(input: entry.input, modifierFlags: flags, action: #selector(pressed(_:)))
          command.wantsPriorityOverSystemBehavior = true
          return command
        }
      }
    }

    @objc private func pressed(_ command: UIKeyCommand) {
      guard let key = Self.keys.first(where: { $0.input == command.input })?.key else { return }
      _ = block?.press(BlockKeyPress(key: key, isExtending: command.modifierFlags.contains(.shift), isToEnd: command.modifierFlags.contains(.command)))
    }

    override func canPerformAction(_ action: Selector, withSender sender: Any?) -> Bool {
      switch action {
      case #selector(copy(_:)), #selector(selectAll(_:)): wantsKeys
      case #selector(cut(_:)), #selector(delete(_:)): wantsKeys && block?.isEditable == true
      case #selector(paste(_:)): wantsKeys && block?.isEditable == true && BlockPasteboard.hasContent
      case #selector(pressed(_:)): wantsKeys
      default: super.canPerformAction(action, withSender: sender)
      }
    }

    override func copy(_ sender: Any?) { block?.copySelection() }
    override func cut(_ sender: Any?) { block?.cutSelection() }
    override func paste(_ sender: Any?) { block?.pasteAtSelection() }
    override func delete(_ sender: Any?) { block?.deleteSelection() }
    override func selectAll(_ sender: Any?) { block?.selectEverything() }
  }
#endif
