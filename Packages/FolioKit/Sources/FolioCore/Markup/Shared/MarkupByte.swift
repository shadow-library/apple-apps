/// ASCII classes for the readers, which work on UTF-8 bytes.
enum MarkupByte {
  static let tab = UInt8(ascii: "\t")
  static let newline = UInt8(ascii: "\n")
  static let space = UInt8(ascii: " ")
  static let backslash = UInt8(ascii: "\\")
  static let backtick = UInt8(ascii: "`")

  static func isDigit(_ byte: UInt8) -> Bool { byte >= UInt8(ascii: "0") && byte <= UInt8(ascii: "9") }
  static func isLetter(_ byte: UInt8) -> Bool { byte | 0x20 >= UInt8(ascii: "a") && byte | 0x20 <= UInt8(ascii: "z") }
  static func isAlphanumeric(_ byte: UInt8) -> Bool { isLetter(byte) || isDigit(byte) }
  static func isBlank(_ byte: UInt8) -> Bool { byte == space || byte == tab }
  /// Space, tab, line feed, form feed and carriage return: what HTML collapses.
  static func isWhitespace(_ byte: UInt8) -> Bool { byte == space || (byte >= 0x09 && byte <= 0x0D && byte != 0x0B) }

  static func isPunctuation(_ byte: UInt8) -> Bool {
    (byte >= 0x21 && byte <= 0x2F) || (byte >= 0x3A && byte <= 0x40) || (byte >= 0x5B && byte <= 0x60) || (byte >= 0x7B && byte <= 0x7E)
  }
  static func lowered(_ byte: UInt8) -> UInt8 { byte >= UInt8(ascii: "A") && byte <= UInt8(ascii: "Z") ? byte | 0x20 : byte }

  /// Whether `word`, in lowercase, is at a place, whatever its case there.
  static func has(_ word: StaticString, at index: Int, in bytes: [UInt8]) -> Bool {
    let count = word.utf8CodeUnitCount
    guard index >= 0, index + count <= bytes.count else { return false }
    let start = word.utf8Start
    for offset in 0..<count where lowered(bytes[index + offset]) != start[offset] { return false }
    return true
  }

  static func trimmed(_ bytes: ArraySlice<UInt8>) -> ArraySlice<UInt8> {
    var slice = bytes
    while let first = slice.first, isWhitespace(first) { slice.removeFirst() }
    while let last = slice.last, isWhitespace(last) { slice.removeLast() }
    return slice
  }

  static func isBlank(_ bytes: ArraySlice<UInt8>) -> Bool { bytes.allSatisfy(isWhitespace) }

  /// Line endings as one line feed, no byte order mark, and no NUL, which no reader means to keep.
  static func lines(of text: String) -> [UInt8] {
    let source = Array(text.utf8)
    let start = source.starts(with: [0xEF, 0xBB, 0xBF]) ? 3 : 0
    guard source.contains(0x0D) || source.contains(0) else { return start == 0 ? source : Array(source[start...]) }
    var result = [UInt8]()
    result.reserveCapacity(source.count)
    var index = start
    let count = source.count
    while index < count {
      let byte = source[index]
      index += 1
      switch byte {
      case 0x0D:
        result.append(newline)
        if index < count, source[index] == newline { index += 1 }
      case 0: result.append(contentsOf: [0xEF, 0xBF, 0xBD])
      default: result.append(byte)
      }
    }
    return result
  }
}

/// How a character beside a run of `*` or `_` decides whether the run can open or close emphasis.
enum MarkupNeighbor {
  case space
  case punctuation
  case other

  init(_ scalar: Unicode.Scalar?) {
    guard let scalar else {
      self = .space
      return
    }
    if scalar.isASCII {
      let byte = UInt8(truncatingIfNeeded: scalar.value)
      self = MarkupByte.isWhitespace(byte) ? .space : MarkupByte.isPunctuation(byte) ? .punctuation : .other
      return
    }
    switch scalar.properties.generalCategory {
    case .spaceSeparator, .lineSeparator, .paragraphSeparator: self = .space
    case .connectorPunctuation, .dashPunctuation, .openPunctuation, .closePunctuation, .initialPunctuation, .finalPunctuation, .otherPunctuation, .mathSymbol, .currencySymbol,
      .modifierSymbol, .otherSymbol:
      self = .punctuation
    default: self = .other
    }
  }

  /// What programs take a character for. Those that follow an older CommonMark see no punctuation in signs such as an emoji.
  static func readings(of scalar: Unicode.Scalar?) -> [MarkupNeighbor] {
    let current = MarkupNeighbor(scalar)
    guard current == .punctuation, let scalar, !scalar.isASCII else { return [current] }
    switch scalar.properties.generalCategory {
    case .mathSymbol, .currencySymbol, .modifierSymbol, .otherSymbol: return [current, .other]
    default: return [current]
    }
  }

  /// Whether a run of `byte` between two characters can open and can close.
  static func flanks(_ byte: UInt8, before: MarkupNeighbor, after: MarkupNeighbor) -> (opens: Bool, closes: Bool) {
    let left = after != .space && (after != .punctuation || before != .other)
    let right = before != .space && (before != .punctuation || after != .other)
    guard byte == UInt8(ascii: "_") else { return (left, right) }
    return (left && (!right || before == .punctuation), right && (!left || after == .punctuation))
  }
}

extension String {
  /// Replaces ASCII signs, which a search by characters would miss before a combining accent.
  func replacingSigns(_ replacement: (UInt8) -> String?) -> String {
    var result = [UInt8]()
    result.reserveCapacity(utf8.count + 16)
    for byte in utf8 { if byte < 0x80, let text = replacement(byte) { result += Array(text.utf8) } else { result.append(byte) } }
    return String(decoding: result, as: UTF8.self)
  }

  /// Line breaks of every system as `\n`.
  var withPlainBreaks: String {
    utf8.contains(0x0D) ? replacing("\r\n", with: "\n").replacingSigns { $0 == 0x0D ? "\n" : nil } : self
  }

  /// A file with one zero in it is no text to most programs.
  var withoutZeros: String { utf8.contains(0) ? replacingSigns { $0 == 0 ? "" : nil } : self }
}

extension [UInt8] {
  func text(_ range: Range<Int>) -> String { String(decoding: self[range], as: UTF8.self) }

  /// The character that ends before an offset.
  func scalar(before index: Int) -> Unicode.Scalar? {
    guard index > 0 else { return nil }
    var start = index - 1
    while start > 0, index - start < 4, self[start] & 0xC0 == 0x80 { start -= 1 }
    return String(decoding: self[start..<index], as: UTF8.self).unicodeScalars.last
  }

  func scalar(at index: Int) -> Unicode.Scalar? {
    guard index < count else { return nil }
    let first = self[index]
    let length = first < 0x80 ? 1 : first < 0xE0 ? 2 : first < 0xF0 ? 3 : 4
    return String(decoding: self[index..<Swift.min(index + length, count)], as: UTF8.self).unicodeScalars.first
  }
}
