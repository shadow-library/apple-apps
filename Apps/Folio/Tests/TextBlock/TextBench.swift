import CoreGraphics
import FolioCore
import Foundation
import Testing

@testable import Folio

/// A text view without a screen: ten letters to a line, each 10 wide and 20 high. It calls its controller back in the order the system's text views do.
@MainActor
final class BenchSurface: BlockTextSurface {
  weak var controller: BlockTextController?
  let storage = NSMutableAttributedString(string: "")
  var typing: [NSAttributedString.Key: Any] = [:]
  var selectedUnits = 0..<0
  var isComposing = false
  var isInWindow = true
  var hasKeyboard = false
  var isKeyboardFree = true
  var isTracking = false
  var usesPointer = true
  var isRightToLeft = false
  let width: CGFloat = 100
  private(set) var timesShown = 0

  var content: NSAttributedString { storage }

  func show(_ text: NSAttributedString, selecting units: Range<Int>) {
    timesShown += 1
    storage.become(text)
    selectedUnits = units
  }

  func place(_ units: Range<Int>) { selectedUnits = units }

  func enter(_ words: String, over units: Range<Int>) {
    storage.replaceCharacters(in: NSRange(units), with: NSAttributedString(string: words, attributes: typing))
    let caret = units.lowerBound + words.utf16.count
    selectedUnits = caret..<caret
    controller?.textChanged()
  }

  func endComposing() {
    isComposing = false
    controller?.textChanged()
  }

  func setTyping(_ attributes: [NSAttributedString.Key: Any]) { typing = attributes }

  func takeKeyboard() {
    hasKeyboard = true
    controller?.focusChanged(true)
  }

  func dropKeyboard() {
    hasKeyboard = false
    controller?.focusChanged(false)
  }

  func caretRect(at unit: Int) -> CGRect { CGRect(x: CGFloat(unit % 10) * 10, y: CGFloat(unit / 10) * 20, width: 1, height: 20) }

  func rects(of units: Range<Int>) -> [CGRect] {
    units.map { CGRect(x: CGFloat($0 % 10) * 10, y: CGFloat($0 / 10) * 20, width: 10, height: 20) }
  }

  func unit(at point: CGPoint) -> Int { min(Int((point.y / 20).rounded(.down)) * 10 + Int((point.x / 10).rounded()), storage.length) }
  func revealCaret() {}
  func sizeChanged() {}
}

/// One block's text on a page that takes up every change, or, with `answers` off, one that has not come round to it yet.
@MainActor
final class TextBench {
  let surface = BenchSurface()
  let controller: BlockTextController
  private(set) var input: BlockTextController.Input
  private(set) var events: [String] = []
  var answers = true
  /// What the page makes of an event, such as a shortcut that turns the block into another.
  var page: (BlockTextEvent, TextBench) -> Void = { _, _ in }

  init(_ text: RichText = .empty, role: BlockTextStyle.Role = .body, isEditable: Bool = true, isFocused: Bool = true) {
    var style = BlockTextStyle()
    style.role = role
    input = BlockTextController.Input(text: text, theme: BlockTextTheme(style: style), isEditable: isEditable)
    controller = BlockTextController(input)
    surface.controller = controller
    input.onEvent = { [weak self] event in self?.take(event) }
    controller.attach(surface, input)
    if isFocused { surface.takeKeyboard() }
    events = []
  }

  var text: RichText { controller.text }

  func update(_ change: (inout BlockTextController.Input) -> Void) {
    change(&input)
    controller.update(input)
    controller.settle()
  }

  /// As the owner selects: the view first, then the controller.
  func select(_ units: Range<Int>) {
    surface.selectedUnits = units
    controller.selectionChanged()
  }

  func type(_ words: String) {
    for letter in words {
      guard controller.willType(String(letter)) else { continue }
      let units = surface.selectedUnits
      surface.storage.replaceCharacters(in: NSRange(units), with: NSAttributedString(string: String(letter), attributes: surface.typing))
      let caret = units.lowerBound + String(letter).utf16.count
      surface.selectedUnits = caret..<caret
      controller.selectionChanged()
      controller.textChanged()
      // As once the event is over.
      if answers { controller.settle() }
    }
  }

  /// True when the key was not left to the view.
  @discardableResult
  func press(_ key: TextKey) -> Bool { controller.press(key) }

  /// What was reported since the last look.
  func taken() -> [String] {
    defer { events = [] }
    return events
  }

  private func take(_ event: BlockTextEvent) {
    events.append(Self.words(for: event))
    if answers, case .changed(let text, _, _) = event {
      input.text = text
      controller.update(input)
    }
    page(event, self)
  }

  private static func words(for event: BlockTextEvent) -> String {
    switch event {
    case .changed(let text, _, let range): "changed \(text.plain) \(range.lowerBound)-\(range.upperBound)"
    case .selected(let range): "selected \(range.lowerBound)-\(range.upperBound)"
    case .composing(let isComposing): "composing \(isComposing)"
    case .focused: "focused"
    case .blurred: "blurred"
    case .placed: "placed"
    case .returned(let range): "returned \(range.lowerBound)-\(range.upperBound)"
    case .backspaceAtStart: "backspace"
    case .deleteAtEnd: "delete"
    case .tab(let backward): backward ? "backtab" : "tab"
    case .escape: "escape"
    case .leaveUp(let x): "up \(Int(x))"
    case .leaveDown(let x): "down \(Int(x))"
    case .leaveBackward: "backward"
    case .leaveForward: "forward"
    case .selectAll: "all"
    case .command(let command): "command \(command)"
    case .restyle(let range, let change): "restyle \(range.lowerBound)-\(range.upperBound) \(name(change))"
    case .paste(let content, let range): "paste \(name(content)) \(range.lowerBound)-\(range.upperBound)"
    case .slash(let id, let range): "slash \(id) \(range.lowerBound)-\(range.upperBound)"
    case .mention(_, let label, let range): "mention \(label) \(range.lowerBound)-\(range.upperBound)"
    case .open: "open"
    }
  }

  private static func name(_ change: InlineStyleChange) -> String {
    switch change {
    case .toggle(let marks): "marks \(marks.rawValue)"
    case .color(let color): "color \(color?.rawValue ?? "none")"
    case .highlight(let color): "highlight \(color?.rawValue ?? "none")"
    case .link(.url(let address)): "link \(address)"
    case .link(nil): "no link"
    case .link: "link"
    case .clear: "clear"
    }
  }

  private static func name(_ content: PastedContent) -> String {
    switch content {
    case .blocks(let blocks): "\(blocks.count) blocks"
    case .url(let url): url.absoluteString
    case .image: "image"
    case .files(let files): "\(files.count) files"
    case .provided(let files): "\(files.sources.count) files"
    case .plain(let words): words
    }
  }
}

extension RichText {
  static func day(_ text: String) -> RichText {
    guard let day = CivilDate(text) else { return .empty }
    return RichText(text, InlineStyle(target: .date(DateValue(day))))
  }

  static func link(_ words: String, _ address: String) -> RichText { RichText(words, InlineStyle(target: .url(address))) }
}
