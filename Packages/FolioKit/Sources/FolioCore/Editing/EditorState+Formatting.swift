import Foundation
import ShadowCore

extension EditorState {
  /// Bold, italic and the like: on the selected text, on all text of the selected blocks, or for what is typed next at a caret. Taken away when all of it has the
  /// mark.
  @discardableResult
  public mutating func toggle(_ mark: TextMarks) -> EditorSelection? {
    let everywhere = selectedTexts.allSatisfy { text, range in text.slice(range).spans.allSatisfy { $0.style.marks.contains(mark) } }
    return restyle(everywhere && !isCaret ? { $0.marks.subtract(mark) } : { $0.marks.formUnion(mark) }, atCaret: { $0.marks.formSymmetricDifference(mark) })
  }

  /// The marks all of the selection has, or those the next typed character gets: what a format bar shows as on.
  public var activeMarks: TextMarks {
    guard !isCaret else { return typingStyle.marks }
    let styles = selectedTexts.flatMap { text, range in text.slice(range).spans.map(\.style.marks) }
    return styles.isEmpty ? [] : styles.dropFirst().reduce(styles[0]) { $0.intersection($1) }
  }

  @discardableResult
  public mutating func setTextColor(_ color: FolioColor?) -> EditorSelection? { restyle { $0.color = color } }

  @discardableResult
  public mutating func setHighlight(_ color: FolioColor?) -> EditorSelection? { restyle { $0.highlight = color } }

  /// Takes marks and colors away from the words, but neither their links nor what the blocks are.
  @discardableResult
  public mutating func clearFormatting() -> EditorSelection? { restyle { $0 = $0.unformatted } }

  /// Whether any of the selected words has a mark or a color, or the next typed character would get one.
  public var canClearFormatting: Bool {
    if case .text(let current) = selection, tree.type(of: current.place.block) == .code { return false }
    return isCaret ? typingStyle.isFormatted : selectedTexts.contains { text, range in text.slice(range).spans.contains(where: \.style.isFormatted) }
  }

  /// The link the caret is in or the selection starts in, with the whole of its text, for showing and changing it.
  public var link: (url: String, range: Range<Int>)? {
    guard case .text(let current) = selection, let text = tree.text(at: current.place) else { return nil }
    return text.link(at: current.range)
  }

  /// Links the selected text to an address, or changes the link the caret is in; nil takes the link away. At a caret outside a link the address itself is put in.
  /// Nil for an address that is not one.
  @discardableResult
  public mutating func setLink(_ address: String?) -> EditorSelection? {
    let url = address.flatMap(LinkAddress.normalized)
    guard url != nil || address == nil else { return nil }
    let change: (inout InlineStyle) -> Void = { style in if !style.isMention { style.target = url.map(InlineTarget.url) } }
    guard case .text(let current) = selection, current.isCaret else { return restyle(change) }
    guard let text = tree.text(at: current.place) else { return nil }
    if let link = text.link(at: current.range) {
      return perform { tree in
        tree.setText(text.restyled(link.range, change), at: current.place)
        return .text(current)
      }
    }
    guard let url, let address else { return nil }
    var style = typingStyle
    style.target = .url(url)
    return replaceText(at: current, with: RichText(address.trimmingCharacters(in: .whitespacesAndNewlines), style))
  }

  /// Puts a mention where its trigger was typed, or over the selection. `label` is what it reads as now.
  @discardableResult
  public mutating func insertMention(_ target: InlineTarget, label: String) -> EditorSelection? {
    guard case .text(let current) = selection, !label.isEmpty else { return nil }
    let spot = trigger.map { TextSelection(current.place, $0.range) } ?? current
    var style = tree.text(at: spot.place)?.typingStyle(over: spot.range) ?? .plain
    style.target = target
    return replaceText(at: spot, with: RichText(label, style))
  }

  /// Puts text over a range, as one step.
  @discardableResult
  public mutating func replaceText(at spot: TextSelection, with new: RichText) -> EditorSelection? {
    guard let text = tree.text(at: spot.place) else { return nil }
    let range = text.fitted(spot.range)
    return perform { tree in
      tree.setText(text.replacing(range, with: new), at: spot.place)
      return .text(TextSelection(spot.place, caret: range.lowerBound + new.length))
    }
  }

  private var isCaret: Bool { if case .text(let current) = selection { current.isCaret } else { false } }

  private var selectedPlaces: [TextSelection] {
    switch selection {
    case .none: []
    case .text(let current): [current]
    case .blocks(let ids):
      ids.compactMap { id in tree.type(of: id) == .code ? nil : tree.text(at: .text(id)).map { TextSelection(.text(id), 0..<$0.length) } }
    }
  }

  private var selectedTexts: [(text: RichText, range: Range<Int>)] {
    selectedPlaces.compactMap { spot in tree.text(at: spot.place).map { ($0, $0.fitted(spot.range)) } }
  }

  private mutating func restyle(_ change: (inout InlineStyle) -> Void) -> EditorSelection? { restyle(change, atCaret: change) }

  private mutating func restyle(_ change: (inout InlineStyle) -> Void, atCaret: (inout InlineStyle) -> Void) -> EditorSelection? {
    if case .text(let current) = selection, current.isCaret {
      guard tree.type(of: current.place.block) != .code else { return nil }
      var style = typingStyle
      atCaret(&style)
      caretStyle = CaretStyle(selection: current, style: style)
      return selection
    }
    let (places, selection) = (selectedPlaces, selection)
    return perform { tree in
      for spot in places {
        guard let text = tree.text(at: spot.place) else { continue }
        tree.setText(text.restyled(text.fitted(spot.range), change), at: spot.place)
      }
      return selection
    }
  }
}

extension RichText {
  /// The link a caret is in or at the edge of, or that a range touches first, with all of its text.
  public func link(at range: Range<Int>) -> (url: String, range: Range<Int>)? {
    var start = 0
    var runs = [(url: String, range: Range<Int>)]()
    for span in spans {
      let end = start + span.text.utf16.count
      if case .url(let url) = span.style.target {
        if let last = runs.last, last.url == url, last.range.upperBound == start {
          runs[runs.count - 1].range = last.range.lowerBound..<end
        } else {
          runs.append((url, start..<end))
        }
      }
      start = end
    }
    return runs.first { range.isEmpty ? $0.range.lowerBound <= range.lowerBound && range.lowerBound <= $0.range.upperBound : $0.range.overlaps(range) }
  }
}

/// Addresses as the owner types them. Only schemes that open a page, a message, a call or a place in another app are let through.
public enum LinkAddress {
  private static let refused: Set<String> = ["javascript", "data", "vbscript", "file", "blob", "about"]

  /// The address with its scheme, or nil for text that is no address.
  public static func normalized(_ text: String) -> String? {
    let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !text.isEmpty, text.utf8.count <= 4096, !text.contains(where: { $0.isWhitespace || $0.isNewline }),
      text.unicodeScalars.allSatisfy({ $0.value >= 0x20 && $0.value != 0x7F })
    else { return nil }
    if let colon = text.firstIndex(of: ":"), text[..<colon].wholeMatch(of: /[A-Za-z][A-Za-z0-9+.\-]*/) != nil, !isPort(text[text.index(after: colon)...], of: text[..<colon]) {
      let scheme = text[..<colon].lowercased()
      let rest = text[text.index(after: colon)...]
      guard !refused.contains(scheme), !rest.isEmpty, rest != "//", rest != "/" else { return nil }
      return scheme + ":" + rest
    }
    if text.wholeMatch(of: /[^@\/:?#]+@[^@\/:?#]+\.[^@\/:?#.]+/) != nil { return "mailto:" + text }
    let host = text.prefix { !"/?#:".contains($0) }
    let labels = host.split(separator: ".", omittingEmptySubsequences: false)
    guard labels.count > 1, labels.allSatisfy({ !$0.isEmpty && $0.allSatisfy { $0.isLetter || $0.isNumber || $0 == "-" } }), labels.last?.contains(where: \.isLetter) ?? false
    else {
      return nil
    }
    return "https://" + text
  }

  /// `example.com:8080/x` has a port after the colon, not a scheme before it.
  private static func isPort(_ rest: Substring, of host: Substring) -> Bool {
    guard host.contains(".") || host.lowercased() == "localhost" else { return false }
    let digits = rest.prefix { $0.isASCII && $0.isNumber }
    return !digits.isEmpty && (digits.endIndex == rest.endIndex || rest[digits.endIndex] == "/")
  }
}
