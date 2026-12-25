import Foundation
import ShadowCore

public struct TextMarks: OptionSet, Hashable, Sendable {
  public let rawValue: Int

  public init(rawValue: Int) {
    self.rawValue = rawValue
  }

  public static let bold = TextMarks(rawValue: 1 << 0)
  public static let italic = TextMarks(rawValue: 1 << 1)
  public static let underline = TextMarks(rawValue: 1 << 2)
  public static let strikethrough = TextMarks(rawValue: 1 << 3)
  public static let code = TextMarks(rawValue: 1 << 4)

  /// One small letter for each mark in stored text; the letters are frozen. Those without a name here are marks of newer builds, which stay on their words.
  private static let letters: [(mark: TextMarks, letter: Character)] =
    "biuscadefghjklmnopqrtvwxyz".enumerated().map { (TextMarks(rawValue: 1 << $0.offset), $0.element) }
  private static let marks = Dictionary(uniqueKeysWithValues: letters.map { ($0.letter, $0.mark) })

  init(letters text: String) {
    self = text.reduce(into: []) { marks, letter in if let mark = Self.marks[letter] { marks.insert(mark) } }
  }

  var letters: String { String(Self.letters.filter { contains($0.mark) }.map(\.letter)) }
}

/// The colours the owner picks from, for text, highlights, callouts, tags and options. The app maps each to its tokens.
public enum FolioColor: String, CaseIterable, Hashable, Sendable, Codable, StoredValue {
  case gray
  case brown
  case orange
  case yellow
  case green
  case teal
  case blue
  case purple
  case pink
  case red
}

/// What a span stands for beyond its words. The span's text is the label it had when it was written, shown when the target cannot be read.
public enum InlineTarget: Hashable, Sendable {
  case url(String)
  case page(PageID)
  /// A block of a page, so that a link opens at the place it points to.
  case block(PageID, BlockID)
  case date(DateValue)
}

public struct InlineStyle: Hashable, Sendable {
  public var marks: TextMarks
  public var color: FolioColor?
  public var highlight: FolioColor?
  public var target: InlineTarget?
  /// What a newer build says of the words, which stays with them.
  var rest = StoredRest()

  public static let plain = InlineStyle()

  public init(marks: TextMarks = [], color: FolioColor? = nil, highlight: FolioColor? = nil, target: InlineTarget? = nil) {
    self.marks = marks
    self.color = color
    self.highlight = highlight
    self.target = target
  }

  /// A mention is edited as one unit; a web link is ordinary text with an address.
  public var isMention: Bool {
    switch target {
    case .page, .block, .date: true
    case .url, nil: false
    }
  }

  /// Without marks and colors, those of newer builds too, but with its link and with what else a newer build says of the words.
  public var unformatted: InlineStyle {
    var style = InlineStyle(target: target)
    style.rest = rest.without("m", "c", "h")
    return style
  }

  public var isFormatted: Bool { self != unformatted }
}

public struct InlineSpan: Hashable, Sendable {
  public var text: String
  public var style: InlineStyle

  public init(_ text: String, _ style: InlineStyle = .plain) {
    self.text = text
    self.style = style
  }
}

/// Text with marks, colours, links and mentions. Spans are never empty and neighbours never share a style, so equal text is equal data. Positions are UTF-16
/// offsets, the unit text views select in.
public struct RichText: Hashable, Sendable {
  public private(set) var spans: [InlineSpan]

  public static let empty = RichText()

  public init(_ spans: [InlineSpan] = []) {
    self.spans = Self.normalized(spans)
  }

  public init(_ text: String, _ style: InlineStyle = .plain) {
    self.init([InlineSpan(text, style)])
  }

  public var plain: String { spans.map(\.text).joined() }
  public var isEmpty: Bool { spans.isEmpty }
  public var length: Int { spans.reduce(0) { $0 + $1.text.utf16.count } }
  public var isBlank: Bool { spans.allSatisfy { $0.text.allSatisfy(\.isWhitespace) && !$0.style.isMention } }

  public static func + (lhs: RichText, rhs: RichText) -> RichText { RichText(lhs.spans + rhs.spans) }

  public mutating func append(_ other: RichText) { self = self + other }

  /// The part between two offsets, clamped to the text and moved off the middle of a character.
  public func slice(_ range: Range<Int>) -> RichText {
    var result = [InlineSpan]()
    var start = 0
    for span in spans {
      let units = span.text.utf16
      let lower = max(range.lowerBound - start, 0)
      let upper = min(range.upperBound - start, units.count)
      start += units.count
      guard lower < upper else { continue }
      let from = Self.boundary(lower, in: span.text)
      let to = Self.boundary(upper, in: span.text)
      if from < to { result.append(InlineSpan(String(span.text[from..<to]), span.style)) }
    }
    return RichText(result)
  }

  public func split(at offset: Int) -> (head: RichText, tail: RichText) {
    (slice(0..<max(offset, 0)), slice(max(offset, 0)..<max(length, offset, 0)))
  }

  public func replacing(_ range: Range<Int>, with text: RichText) -> RichText {
    slice(0..<max(range.lowerBound, 0)) + text + slice(range.upperBound..<max(length, range.upperBound))
  }

  /// Changes the style of every span inside a range.
  public func restyled(_ range: Range<Int>, _ change: (inout InlineStyle) -> Void) -> RichText {
    guard !range.isEmpty else { return self }
    let changed = slice(range).spans.map { span in
      var span = span
      change(&span.style)
      return span
    }
    return replacing(range, with: RichText(changed))
  }

  /// Adds the mark to the range, or takes it away when all of the range has it.
  public func toggling(_ mark: TextMarks, in range: Range<Int>) -> RichText {
    let everywhere = slice(range).spans.allSatisfy { $0.style.marks.contains(mark) }
    return restyled(range) { style in if everywhere { style.marks.remove(mark) } else { style.marks.insert(mark) } }
  }

  /// The style typing takes at an offset: that of the character before it, without a mention's target.
  public func style(at offset: Int) -> InlineStyle {
    var start = 0
    var found = spans.first?.style ?? .plain
    for span in spans {
      guard start < offset else { break }
      found = span.style
      start += span.text.utf16.count
    }
    if found.isMention { found.target = nil }
    return found
  }

  /// Every page and block the text points to.
  public var targets: [InlineTarget] { spans.compactMap(\.style.target) }

  /// Rewrites every target, as a copy does when its pages get new ids; nil turns a span into plain text.
  public func mappingTargets(_ transform: (InlineTarget) -> InlineTarget?) -> RichText {
    mappingStyles { style in style.target = style.target.flatMap(transform) }
  }

  func mappingStyles(_ change: (inout InlineStyle) -> Void) -> RichText {
    RichText(
      spans.map { span in
        var span = span
        change(&span.style)
        return span
      })
  }

  /// Splits at line breaks, each line keeping its styles.
  public func lines() -> [RichText] {
    var lines = [[InlineSpan]]()
    var current = [InlineSpan]()
    for span in spans {
      let parts = span.text.replacingOccurrences(of: "\r\n", with: "\n").split(separator: "\n", omittingEmptySubsequences: false)
      for (index, part) in parts.enumerated() {
        if index > 0 {
          lines.append(current)
          current = []
        }
        current.append(InlineSpan(String(part), span.style))
      }
    }
    lines.append(current)
    return lines.map { RichText($0) }
  }

  private static func boundary(_ offset: Int, in text: String) -> String.Index {
    let index = text.utf16.index(text.startIndex, offsetBy: offset, limitedBy: text.endIndex) ?? text.endIndex
    return String.Index(index, within: text) ?? text.rangeOfComposedCharacterSequence(at: index).lowerBound
  }

  private static func normalized(_ spans: [InlineSpan]) -> [InlineSpan] {
    var result = [InlineSpan]()
    for var span in spans where !span.text.isEmpty {
      if !span.style.rest.isEmpty { span.style.rest = span.style.rest.settled(under: span.style.members) }
      if result.last?.style == span.style, !span.style.isMention {
        result[result.count - 1].text += span.text
      } else {
        result.append(span)
      }
    }
    return result
  }
}

extension RichText: ExpressibleByStringLiteral {
  public init(stringLiteral value: String) {
    self.init(value)
  }
}

extension InlineSpan: StoredValue {
  /// Plain text is a bare string. A span has its words whatever else is said of them, so a newer build's are shown as words; the member names are frozen.
  public init?(stored: JSONValue) {
    if let text = stored.stringValue {
      self.init(text)
      return
    }
    guard var members = stored.objectValue, let text = members.removeValue(forKey: "t")?.stringValue else { return nil }
    self.init(text, InlineStyle(members: members))
  }

  public var stored: JSONValue {
    guard style != .plain else { return .string(text) }
    return .object(style.rest.completing(style.members).merging(["t": .string(text)]) { $1 })
  }
}

extension InlineStyle {
  fileprivate init(members: [String: JSONValue]) {
    let target: InlineTarget? =
      if let url = members["l"]?.stringValue {
        .url(url)
      } else if let page = members["p"].flatMap(PageID.init(stored:)) {
        members["k"].flatMap(BlockID.init(stored:)).map { .block(page, $0) } ?? .page(page)
      } else {
        members["d"].flatMap(DateValue.init(stored:)).map { .date($0) }
      }
    self.init(
      marks: TextMarks(letters: members["m"]?.stringValue ?? ""), color: members["c"].flatMap(FolioColor.init(stored:)), highlight: members["h"].flatMap(FolioColor.init(stored:)),
      target: target)
    rest = StoredRest(of: members, readAs: self.members)
  }

  fileprivate var members: [String: JSONValue] {
    var members = [String: JSONValue]()
    if !marks.isEmpty { members["m"] = .string(marks.letters) }
    members["c"] = color?.stored
    members["h"] = highlight?.stored
    switch target {
    case .url(let url): members["l"] = .string(url)
    case .page(let page): members["p"] = page.stored
    case .block(let page, let block):
      members["p"] = page.stored
      members["k"] = block.stored
    case .date(let date): members["d"] = date.stored
    case nil: break
    }
    return members
  }
}

extension RichText: StoredValue {
  public init?(stored: JSONValue) {
    guard let spans = [InlineSpan](stored: stored) else { return nil }
    self.init(spans)
  }

  public var stored: JSONValue { spans.stored }
}
