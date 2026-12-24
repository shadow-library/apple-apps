import Foundation

/// Reads the small parts of Markdown that links are made of.
struct MarkdownScanner {
  static let longestLabel = 999

  private let bytes: [UInt8]
  private(set) var position: Int

  init(_ bytes: [UInt8], _ position: Int) {
    self.bytes = bytes
    self.position = position
  }

  var isAtEnd: Bool { position >= bytes.count }

  @discardableResult
  mutating func skipWhitespace() -> Bool {
    let start = position
    while position < bytes.count, MarkupByte.isWhitespace(bytes[position]) { position += 1 }
    return position > start
  }

  mutating func take(_ byte: UInt8) -> Bool {
    guard position < bytes.count, bytes[position] == byte else { return false }
    position += 1
    return true
  }

  /// `<any address>` or an address without spaces whose parentheses match.
  mutating func address() -> String? {
    let start = position
    if take(UInt8(ascii: "<")) {
      while position < bytes.count, bytes[position] != MarkupByte.newline, bytes[position] != UInt8(ascii: "<") {
        if bytes[position] == UInt8(ascii: ">") {
          position += 1
          return unescaped(start + 1..<position - 1)
        }
        position += bytes[position] == MarkupByte.backslash ? 2 : 1
      }
      position = start
      return nil
    }
    var depth = 0
    scan: while position < bytes.count {
      switch bytes[position] {
      case MarkupByte.backslash where position + 1 < bytes.count && MarkupByte.isPunctuation(bytes[position + 1]): position += 1
      case UInt8(ascii: "("):
        depth += 1
        if depth > 32 { break scan }
      case UInt8(ascii: ")"):
        if depth == 0 { break scan }
        depth -= 1
      case 0...0x20, 0x7F: break scan
      default: break
      }
      position += 1
    }
    guard depth == 0 else {
      position = start
      return nil
    }
    return unescaped(start..<position)
  }

  mutating func title() -> String? {
    guard position < bytes.count else { return nil }
    let start = position
    let end: UInt8
    switch bytes[position] {
    case UInt8(ascii: "\""), UInt8(ascii: "'"): end = bytes[position]
    case UInt8(ascii: "("): end = UInt8(ascii: ")")
    default: return nil
    }
    position += 1
    while position < bytes.count {
      if bytes[position] == end {
        position += 1
        return unescaped(start + 1..<position - 1)
      }
      if end == UInt8(ascii: ")"), bytes[position] == UInt8(ascii: "(") { break }
      position += bytes[position] == MarkupByte.backslash ? 2 : 1
    }
    position = start
    return nil
  }

  /// The label in brackets, folded for comparing; empty for `[]`.
  mutating func label() -> String? {
    let start = position
    guard take(UInt8(ascii: "[")) else { return nil }
    while position < bytes.count, position - start <= Self.longestLabel, bytes[position] != UInt8(ascii: "[") {
      if bytes[position] == UInt8(ascii: "]") {
        position += 1
        return Self.normalized(bytes[start + 1..<position - 1])
      }
      position += bytes[position] == MarkupByte.backslash ? 2 : 1
    }
    position = start
    return nil
  }

  /// `[label]: address "title"` up to the end of its line. A footnote's text is no address, and neither is a lone word, so that a note such as `[Monday]: call` stays.
  mutating func definition() -> (label: String, definition: MarkdownDefinition)? {
    let start = position
    guard let label = label(), !label.isEmpty, !label.hasPrefix("^"), take(UInt8(ascii: ":")) else {
      position = start
      return nil
    }
    skipWhitespace()
    let isBracketed = position < bytes.count && bytes[position] == UInt8(ascii: "<")
    guard let address = address(), isBracketed || Self.looksLikeAddress(address) else {
      position = start
      return nil
    }
    let end = position
    if skipWhitespace(), let title = title(), skipToLineEnd() { return (label, MarkdownDefinition(address: address, title: title)) }
    position = end
    guard skipToLineEnd() else {
      position = start
      return nil
    }
    return (label, MarkdownDefinition(address: address, title: nil))
  }

  private mutating func skipToLineEnd() -> Bool {
    while position < bytes.count, MarkupByte.isBlank(bytes[position]) { position += 1 }
    return isAtEnd || take(MarkupByte.newline)
  }

  private static func looksLikeAddress(_ text: String) -> Bool { text.dropLast().contains { "/.#:@".contains($0) } || text.hasPrefix("#") }

  func unescaped(_ range: Range<Int>) -> String {
    let range = range.lowerBound..<min(range.upperBound, bytes.count)
    guard bytes[range].contains(where: { $0 == MarkupByte.backslash || $0 == UInt8(ascii: "&") }) else { return bytes.text(range) }
    var result = [UInt8]()
    var index = range.lowerBound
    while index < range.upperBound {
      if bytes[index] == MarkupByte.backslash, index + 1 < range.upperBound, MarkupByte.isPunctuation(bytes[index + 1]) {
        result.append(bytes[index + 1])
        index += 2
      } else if bytes[index] == UInt8(ascii: "&"), let reference = CharacterReference.read(at: index, in: bytes, limit: range.upperBound) {
        result.append(contentsOf: reference.text.utf8)
        index = reference.end
      } else {
        result.append(bytes[index])
        index += 1
      }
    }
    return String(decoding: result, as: UTF8.self)
  }

  static func normalized(_ label: ArraySlice<UInt8>) -> String { String(decoding: label, as: UTF8.self).lowercased().split(whereSeparator: \.isWhitespace).joined(separator: " ") }

  static func find(_ word: StaticString, in bytes: [UInt8], from start: Int) -> Int? {
    var index = start
    let first = word.utf8Start[0]
    while index + word.utf8CodeUnitCount <= bytes.count {
      if bytes[index] == first, MarkupByte.has(word, at: index, in: bytes) { return index }
      index += 1
    }
    return nil
  }

  /// The end of `<https://…>` or `<name@example.com>`.
  static func autolinkEnd(in bytes: [UInt8], from start: Int) -> Int? {
    var index = start + 1
    while index < bytes.count, bytes[index] > 0x20, bytes[index] != UInt8(ascii: "<"), bytes[index] != UInt8(ascii: ">") { index += 1 }
    guard index < bytes.count, bytes[index] == UInt8(ascii: ">"), index > start + 1 else { return nil }
    let words = bytes[start + 1..<index]
    if let colon = words.firstIndex(of: UInt8(ascii: ":")), (2...32).contains(colon - start - 1), MarkupByte.isLetter(bytes[start + 1]),
      bytes[start + 1..<colon].allSatisfy({ MarkupByte.isAlphanumeric($0) || $0 == UInt8(ascii: "+") || $0 == UInt8(ascii: ".") || $0 == UInt8(ascii: "-") })
    {
      return index + 1
    }
    guard let at = words.firstIndex(of: UInt8(ascii: "@")), at > start + 1,
      words[..<at].allSatisfy({ MarkupByte.isAlphanumeric($0) || (MarkupByte.isPunctuation($0) && !"()<>[]\\,;:@\"".utf8.contains($0)) }),
      domainEnd(in: bytes, from: at + 1, needsDot: false) == index
    else { return nil }
    return index + 1
  }

  /// The bare address around a `:`, `.` or `@`, none of it before `floor`.
  static func bareAddress(at index: Int, _ byte: UInt8, after floor: Int, in bytes: [UInt8], stopsAtBracket: Bool) -> (range: Range<Int>, prefix: String)? {
    if byte == UInt8(ascii: "@") { return mailAddress(at: index, after: floor, in: bytes) }
    var start = index
    let domain: Int
    if byte == UInt8(ascii: ":") {
      while start > floor, MarkupByte.isLetter(bytes[start - 1]) { start -= 1 }
      let isWeb = (index - start == 4 && MarkupByte.has("http://", at: start, in: bytes)) || (index - start == 5 && MarkupByte.has("https://", at: start, in: bytes))
      guard isWeb else { return nil }
      domain = index + 3
    } else {
      start = index - 3
      guard start >= floor, MarkupByte.has("www.", at: start, in: bytes) else { return nil }
      domain = index + 1
    }
    if start > 0, MarkupNeighbor(bytes.scalar(before: start)) == .other { return nil }
    guard domain < bytes.count, bytes[domain] >= 0x80 || MarkupByte.isAlphanumeric(bytes[domain]) || bytes[domain] == UInt8(ascii: "[") else { return nil }
    var end = domain
    scan: while end < bytes.count {
      switch bytes[end] {
      case 0...0x20, UInt8(ascii: "<"), MarkupByte.backtick: break scan
      case UInt8(ascii: "]") where stopsAtBracket: break scan
      case 0x80...0xFF:
        guard let scalar = bytes.scalar(at: end) else { break scan }
        if MarkupNeighbor(scalar) != .other { break scan }
        end += max(String(Character(scalar)).utf8.count, 1)
      default: end += 1
      }
    }
    end = trimmedEnd(domain, min(end, bytes.count), in: bytes)
    guard end > domain else { return nil }
    return (start..<end, byte == UInt8(ascii: ":") ? "" : "https://")
  }

  /// Leaves out what closes the sentence rather than the address: punctuation, and a parenthesis that was not opened in it.
  private static func trimmedEnd(_ start: Int, _ limit: Int, in bytes: [UInt8]) -> Int {
    var end = limit
    var open = 0
    for byte in bytes[start..<limit] { open += byte == UInt8(ascii: "(") ? 1 : byte == UInt8(ascii: ")") ? -1 : 0 }
    while end > start {
      switch bytes[end - 1] {
      case UInt8(ascii: "?"), UInt8(ascii: "!"), UInt8(ascii: "."), UInt8(ascii: ","), UInt8(ascii: ":"), UInt8(ascii: ";"), UInt8(ascii: "*"), UInt8(ascii: "_"),
        UInt8(ascii: "~"), UInt8(ascii: "'"), UInt8(ascii: "\""), UInt8(ascii: "\\"):
        end -= 1
      case UInt8(ascii: "=") where end - 2 >= start && bytes[end - 2] == UInt8(ascii: "="): end -= 2
      case UInt8(ascii: ")") where open < 0:
        open += 1
        end -= 1
      default: return end
      }
    }
    return end
  }

  private static func mailAddress(at index: Int, after floor: Int, in bytes: [UInt8]) -> (range: Range<Int>, prefix: String)? {
    var start = index
    while start > floor, MarkupByte.isAlphanumeric(bytes[start - 1]) || [UInt8(ascii: "."), UInt8(ascii: "_"), UInt8(ascii: "-"), UInt8(ascii: "+")].contains(bytes[start - 1]) {
      start -= 1
    }
    while start < index, !MarkupByte.isAlphanumeric(bytes[start]) { start += 1 }
    guard start < index, MarkupNeighbor(bytes.scalar(before: start)) != .other || start > floor, let end = domainEnd(in: bytes, from: index + 1, needsDot: true) else { return nil }
    return (start..<end, "mailto:")
  }

  private static func domainEnd(in bytes: [UInt8], from start: Int, needsDot: Bool) -> Int? {
    var end = start
    var dots = 0
    while end < bytes.count {
      if bytes[end] == UInt8(ascii: "."), end > start, end + 1 < bytes.count, MarkupByte.isAlphanumeric(bytes[end + 1]), bytes[end - 1] != UInt8(ascii: "-") {
        dots += 1
      } else if !(MarkupByte.isAlphanumeric(bytes[end]) || (bytes[end] == UInt8(ascii: "-") && end > start)) {
        break
      }
      end += 1
    }
    while end > start, bytes[end - 1] == UInt8(ascii: "-") { end -= 1 }
    guard end > start, dots > 0 || !needsDot, end == bytes.count || (bytes[end] != UInt8(ascii: "_") && bytes[end] < 0x80) else { return nil }
    return end
  }
}
