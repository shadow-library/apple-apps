import Foundation

struct HTMLTagToken {
  let tag: HTMLTag
  let name: String
  let isEnd: Bool
  var isSelfClosing = false
  var attributes = [(name: String, value: String)]()
  /// The offset after the tag.
  var end = 0

  subscript(name: String) -> String? { attributes.first { $0.name == name }?.value }

  /// An attribute that holds an address, without the spaces around it and the line breaks in it.
  func address(_ name: String) -> String? {
    guard let value = self[name] else { return nil }
    guard value.utf8.contains(where: { MarkupByte.isWhitespace($0) }) else { return value }
    return String(value.unicodeScalars.filter { $0 != "\n" && $0 != "\r" && $0 != "\t" }).trimmingCharacters(in: .whitespaces)
  }

  var classes: [Substring] { self["class"]?.split(whereSeparator: \.isWhitespace) ?? [] }
  func has(_ name: String) -> Bool { classes.contains { $0 == name } }
}

/// Splits HTML into tags and text the way browsers do: any input is accepted, and reading takes time linear in its length.
struct HTMLTokens {
  enum Token {
    case text(Range<Int>)
    /// Text without character references, from a CDATA section.
    case plain(Range<Int>)
    case tag(HTMLTagToken)
    case comment(Range<Int>)
  }

  let bytes: [UInt8]
  private(set) var position = 0
  private var hasNoCommentEnd = false
  private var hasNoTagEnd = false
  private var missingQuotes: Set<UInt8> = []

  init(_ bytes: [UInt8]) {
    self.bytes = bytes
  }

  mutating func next() -> Token? {
    let bytes = bytes
    let count = bytes.count
    guard position < count else { return nil }
    let start = position
    if bytes[start] == UInt8(ascii: "<"), let token = readMarkup() { return token }
    var index = start + 1
    while index < count, bytes[index] != UInt8(ascii: "<") { index += 1 }
    position = index
    return .text(start..<index)
  }

  /// The characters up to an element's end tag, or up to the end of the input when there is none. Leaves the position after the end tag.
  mutating func rawText(of name: String) -> Range<Int> {
    let start = position
    let bytes = bytes
    let count = bytes.count
    let letters = Array(name.utf8)
    var index = start
    while index < count {
      guard bytes[index] == UInt8(ascii: "<"), index + 2 + letters.count <= count, bytes[index + 1] == UInt8(ascii: "/"),
        letters.indices.allSatisfy({ MarkupByte.lowered(bytes[index + 2 + $0]) == letters[$0] }),
        index + 2 + letters.count == count || !MarkupByte.isAlphanumeric(bytes[index + 2 + letters.count])
      else {
        index += 1
        continue
      }
      position = index
      while position < count, bytes[position] != UInt8(ascii: ">") { position += 1 }
      position = min(position + 1, count)
      return start..<index
    }
    position = count
    return start..<count
  }

  /// The line break right after `<pre>` is no part of its text.
  mutating func skipLineBreak() { if position < bytes.count, bytes[position] == MarkupByte.newline { position += 1 } }

  private mutating func readMarkup() -> Token? {
    let start = position
    guard start + 1 < bytes.count else { return nil }
    let next = bytes[start + 1]
    if MarkupByte.isLetter(next) || (next == UInt8(ascii: "/") && start + 2 < bytes.count && MarkupByte.isLetter(bytes[start + 2])) { return readTag() }
    guard next == UInt8(ascii: "!") || next == UInt8(ascii: "?") || next == UInt8(ascii: "/") else { return nil }
    if MarkupByte.has("<!--", at: start, in: bytes), !hasNoCommentEnd {
      if MarkupByte.has("<!-->", at: start, in: bytes) || MarkupByte.has("<!--->", at: start, in: bytes) {
        position = start + (bytes[start + 4] == UInt8(ascii: ">") ? 5 : 6)
        return .comment(position..<position)
      }
      if let end = MarkdownScanner.find("-->", in: bytes, from: start + 4) {
        position = end + 3
        return .comment(start + 4..<end)
      }
      hasNoCommentEnd = true
    }
    if MarkupByte.has("<![cdata[", at: start, in: bytes) {
      let end = MarkdownScanner.find("]]>", in: bytes, from: start + 9)
      position = end.map { $0 + 3 } ?? bytes.count
      return .plain(start + 9..<(end ?? bytes.count))
    }
    guard let end = tagEnd(after: start) else { return nil }
    position = end + 1
    return .comment(start + 1..<end)
  }

  /// The next `>`; the search is made only once when there is none left.
  private mutating func tagEnd(after start: Int) -> Int? {
    guard !hasNoTagEnd else { return nil }
    var index = start
    while index < bytes.count {
      if bytes[index] == UInt8(ascii: ">") { return index }
      index += 1
    }
    hasNoTagEnd = true
    return nil
  }

  private mutating func readTag() -> Token? {
    guard !hasNoTagEnd else { return nil }
    let start = position
    var missing: UInt8?
    if let tag = Self.tag(at: start, in: bytes, isStrict: false, without: missingQuotes, missing: &missing) {
      position = tag.end
      return .tag(tag)
    }
    // A quotation mark without its partner would swallow the rest of the text, so it counts as an ordinary character from here on.
    if let missing, missingQuotes.insert(missing).inserted { return readTag() }
    hasNoTagEnd = true
    return nil
  }

  /// A tag in the strict form Markdown asks for.
  static func strictTag(at start: Int, in bytes: [UInt8]) -> HTMLTagToken? {
    var missing: UInt8?
    return tag(at: start, in: bytes, isStrict: true, without: [], missing: &missing)
  }

  private static func tag(at start: Int, in bytes: [UInt8], isStrict: Bool, without missingQuotes: Set<UInt8>, missing: inout UInt8?) -> HTMLTagToken? {
    let count = bytes.count
    var index = start + 1
    let isEnd = index < count && bytes[index] == UInt8(ascii: "/")
    if isEnd { index += 1 }
    let nameStart = index
    guard index < count, MarkupByte.isLetter(bytes[index]) else { return nil }
    while index < count, isStrict ? MarkupByte.isAlphanumeric(bytes[index]) || bytes[index] == UInt8(ascii: "-") : !isTagBreak(bytes[index]) { index += 1 }
    let name = String(decoding: bytes[nameStart..<index].map(MarkupByte.lowered), as: UTF8.self)
    var tag = HTMLTagToken(tag: HTMLTag(name: name), name: name, isEnd: isEnd)
    if isStrict, index < count, !isTagBreak(bytes[index]) { return nil }
    while true {
      let gap = index
      while index < count, MarkupByte.isWhitespace(bytes[index]) { index += 1 }
      guard index < count else { return nil }
      switch bytes[index] {
      case UInt8(ascii: ">"):
        tag.end = index + 1
        return tag
      case UInt8(ascii: "/"):
        index += 1
        if index < count, bytes[index] == UInt8(ascii: ">") {
          tag.isSelfClosing = true
          tag.end = index + 1
          return tag
        }
        if isStrict { return nil }
        continue
      default: break
      }
      if isStrict {
        let byte = bytes[index]
        guard index > gap, !isEnd, MarkupByte.isLetter(byte) || byte == UInt8(ascii: "_") || byte == UInt8(ascii: ":") else { return nil }
      }
      let attributeStart = index
      index += 1
      while index < count, !isTagBreak(bytes[index]), bytes[index] != UInt8(ascii: "="), !isStrict || !"\"'<".utf8.contains(bytes[index]) { index += 1 }
      let attribute = String(decoding: bytes[attributeStart..<index].map(MarkupByte.lowered), as: UTF8.self)
      var next = index
      while next < count, MarkupByte.isWhitespace(bytes[next]) { next += 1 }
      guard next < count, bytes[next] == UInt8(ascii: "=") else {
        tag.attributes.append((attribute, ""))
        continue
      }
      index = next + 1
      while index < count, MarkupByte.isWhitespace(bytes[index]) { index += 1 }
      guard index < count else { return nil }
      let quote = bytes[index]
      let valueStart: Int
      let valueEnd: Int
      if quote == UInt8(ascii: "\"") || quote == UInt8(ascii: "'"), !missingQuotes.contains(quote) {
        valueStart = index + 1
        index = valueStart
        while index < count, bytes[index] != quote { index += 1 }
        guard index < count else {
          missing = quote
          return nil
        }
        valueEnd = index
        index += 1
      } else {
        valueStart = index
        while index < count, !MarkupByte.isWhitespace(bytes[index]), bytes[index] != UInt8(ascii: ">"), !isStrict || !"\"'=<`".utf8.contains(bytes[index]) { index += 1 }
        valueEnd = index
        if isStrict, valueStart == valueEnd { return nil }
      }
      tag.attributes.append((attribute, CharacterReference.decoded(bytes, valueStart..<valueEnd, lenient: true)))
    }
  }

  private static func isTagBreak(_ byte: UInt8) -> Bool { MarkupByte.isWhitespace(byte) || byte == UInt8(ascii: "/") || byte == UInt8(ascii: ">") }
}
