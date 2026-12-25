import Foundation

/// The last undo step while more typing still belongs to it.
struct OpenTyping: Sendable {
  let place: TextPlace
  var caret: Int
  var at: Date
  var hesitated: Bool
}

extension EditorState {
  /// Typing goes on in one undo step until a pause this long.
  public static let typingPause: TimeInterval = 3
  /// After a pause this long the step ends at the next word.
  public static let typingHesitation: TimeInterval = 1

  /// Takes over a text as the text view has it after typing, with the selection it has now. Stretches of typing at one place become one undo step. `seen` is the
  /// text the view had before. When another device's has taken the place of that one, nobody here has read it, and saving keeps it as a conflict.
  @discardableResult
  public mutating func setText(_ text: RichText, of place: TextPlace, over seen: RichText? = nil, selection range: Range<Int>, at now: Date) -> EditorSelection? {
    if let seen, let current = tree.text(at: place), current != seen, current != text, current == base.text(at: place) { tree.forgetVersion(of: place) }
    return write(text, of: place, before: nil, after: range, at: now)
  }

  /// Types plain characters over a range, or over the selection in the place, in the style the caret has.
  @discardableResult
  public mutating func insertText(_ characters: String, replacing range: Range<Int>? = nil, in place: TextPlace, at now: Date) -> EditorSelection? {
    guard let text = tree.text(at: place) else { return nil }
    let current: Range<Int>? = if case .text(let selection) = selection, selection.place == place { selection.range } else { nil }
    let replaced = text.fitted(range ?? current ?? text.length..<text.length)
    let style = replaced == current ? typingStyle : text.typingStyle(over: replaced)
    let typed = RichText(characters.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n"), style)
    let caret = replaced.lowerBound + typed.length
    return write(text.replacing(replaced, with: typed), of: place, before: replaced, after: caret..<caret, at: now)
  }

  /// The style the next typed character takes: the one asked for at this caret, or that of the text around it. A link ends where its text ends.
  public var typingStyle: InlineStyle {
    guard case .text(let current) = selection, let text = tree.text(at: current.place) else { return .plain }
    if let caretStyle, caretStyle.selection == current { return caretStyle.style }
    return text.typingStyle(over: current.range)
  }

  private mutating func write(_ text: RichText, of place: TextPlace, before: Range<Int>?, after range: Range<Int>, at now: Date) -> EditorSelection? {
    guard let old = tree.text(at: place), let was = tree.placed[place.block] else { return nil }
    tree.setText(text, at: place)
    guard let new = tree.text(at: place), let placed = tree.placed[place.block] else { return nil }
    let target = TextSelection(place, new.fitted(range))
    guard placed != was else { return land(.text(target)) }
    let caretBefore = before ?? Self.caret(before: selection, target, old, new)
    let patch = BlockPatch([place.block: BlockPatch.Entry(before: was, after: placed)])
    let start = target.range.lowerBound - (new.length - old.length)
    if var open = typing, let last = past.last, open.place == place, open.caret == start || (new.length < old.length && open.caret == target.range.lowerBound) {
      let idle = now.timeIntervalSince(open.at)
      open.hesitated = open.hesitated || idle >= Self.typingHesitation
      if idle < Self.typingPause, !(open.hesitated && old.isWordStart(open.caret)) {
        past[past.count - 1] = EditStep(patch: last.patch.followed(by: patch), before: last.before, after: .text(target), mark: last.mark)
        open.caret = target.range.lowerBound
        open.at = now
        return finishTyping(open, at: target)
      }
    }
    record(EditStep(patch: patch, before: .text(TextSelection(place, caretBefore)), after: .text(target), mark: stepMark))
    return finishTyping(OpenTyping(place: place, caret: target.range.lowerBound, at: now, hesitated: false), at: target)
  }

  private mutating func finishTyping(_ open: OpenTyping, at target: TextSelection) -> EditorSelection {
    typing = open
    future = []
    noteChange(of: [target.place.block])
    if let dismissedTrigger, trigger(at: target)?.range.lowerBound != dismissedTrigger.range.lowerBound || dismissedTrigger.place != target.place { self.dismissedTrigger = nil }
    return land(.text(target))
  }

  /// Where the caret was before typing. A text view may already have told of the new one, so that is worked out from what changed.
  private static func caret(before selection: EditorSelection, _ target: TextSelection, _ old: RichText, _ new: RichText) -> Range<Int> {
    if case .text(let known) = selection, known.place == target.place, known.range != target.range { return known.range }
    let end = RichText.change(from: old, to: new).old.upperBound
    return end..<end
  }
}

extension RichText {
  /// The style a character typed over a range, or at a caret, takes from the text around it. A link ends where its text ends.
  public func typingStyle(over range: Range<Int>) -> InlineStyle {
    guard range.isEmpty else {
      var style = slice(range).spans.first?.style ?? .plain
      if style.isMention { style.target = nil }
      return style
    }
    var style = style(at: range.lowerBound)
    // Neither a link nor what a newer build says of the words before goes on past their end.
    let next = range.lowerBound == 0 ? nil : slice(range.lowerBound..<length).spans.first?.style
    if next?.target != style.target { style.target = nil }
    if next?.rest != style.rest { style.rest = StoredRest() }
    return style
  }

  /// Whether a new word begins at an offset: after a space or a line break.
  func isWordStart(_ offset: Int) -> Bool { offset == 0 || slice(max(offset - 2, 0)..<offset).plain.last?.isWhitespace ?? true }
}
