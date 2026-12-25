import Foundation

/// Reads the bytes of a PDF from one place on. A value is handed out as it is written.
struct PDFScanner {
  /// Values inside one another.
  private static let deepest = 64
  private static let spaces: [UInt8] = [0, 9, 10, 12, 13, 32]
  private static let delimiters = Array("()<>[]{}/%".utf8)

  private let data: Data
  private var place: Int

  init(_ data: Data, at place: Int) {
    self.data = data
    self.place = place
  }

  /// Never negative and never too long to count with.
  static func number(_ word: String) -> Int? {
    word.utf8.count <= 10 && word.utf8.allSatisfy { (UInt8(ascii: "0")...UInt8(ascii: "9")).contains($0) } ? Int(word) : nil
  }

  static func reference(_ value: String) -> PDFReference? { references(value).first }

  static func references(_ value: String) -> [PDFReference] {
    let words = value.split { $0.isWhitespace || $0 == "[" || $0 == "]" }.map(String.init)
    return words.indices.compactMap { index in
      guard words[index] == "R", index >= 2, let number = Self.number(words[index - 2]), let generation = Self.number(words[index - 1]) else { return nil }
      return PDFReference(number: number, generation: generation)
    }
  }

  /// One character for each byte, so that what is written back is what was read.
  private func text(from start: Int) -> String {
    String(String.UnicodeScalarView(data[data.startIndex + start..<data.startIndex + place].map { Unicode.Scalar($0) }))
  }

  /// The other way round of `text`.
  static func bytes(_ text: String) -> Data { Data(text.unicodeScalars.map { UInt8(truncatingIfNeeded: $0.value) }) }

  mutating func word() -> String? {
    skipSpace()
    let start = place
    skipWord()
    return place > start ? text(from: start) : nil
  }

  /// Moves on only when this word comes next.
  mutating func take(_ word: String) -> Bool {
    var ahead = self
    guard ahead.word() == word else { return false }
    self = ahead
    return true
  }

  /// Moves on only when a number comes next.
  mutating func integer() -> Int? {
    var ahead = self
    guard let number = ahead.word().flatMap(Self.number) else { return nil }
    self = ahead
    return number
  }

  mutating func members() throws(FolioError) -> [String: String] {
    guard take(sign: "<<") else { throw .damagedPDF("A dictionary of the PDF is missing.") }
    var members: [String: String] = [:]
    while !take(sign: ">>") {
      guard take(sign: "/"), let key = word() else { throw .damagedPDF("A dictionary of the PDF is not whole.") }
      members[key] = try value()
    }
    return members
  }

  private mutating func value() throws(FolioError) -> String {
    skipSpace()
    let start = place
    try skipValue(inside: 0)
    return text(from: start)
  }

  private func byte(_ ahead: Int = 0) -> UInt8? {
    let index = place + ahead
    return index >= 0 && index < data.count ? data[data.startIndex + index] : nil
  }

  private mutating func take(sign: String) -> Bool {
    skipSpace()
    guard sign.utf8.enumerated().allSatisfy({ byte($0.offset) == $0.element }) else { return false }
    place += sign.utf8.count
    return true
  }

  private mutating func skipSpace() {
    while let byte = byte() {
      if byte == UInt8(ascii: "%") {
        while let next = self.byte(), next != 10, next != 13 { place += 1 }
      } else if Self.spaces.contains(byte) {
        place += 1
      } else {
        return
      }
    }
  }

  private mutating func skipWord() {
    while let byte = byte(), !Self.spaces.contains(byte), !Self.delimiters.contains(byte) { place += 1 }
  }

  private mutating func skipValue(inside depth: Int) throws(FolioError) {
    guard depth < Self.deepest else { throw .damagedPDF("The values of the PDF are nested too deeply.") }
    if take(sign: "<<") {
      try skipValues(until: ">>", inside: depth)
    } else if take(sign: "[") {
      try skipValues(until: "]", inside: depth)
    } else if take(sign: "(") {
      try skipText()
    } else if take(sign: "<") {
      while let byte = byte(), byte != UInt8(ascii: ">") { place += 1 }
      guard take(sign: ">") else { throw .damagedPDF("A text of the PDF has no end.") }
    } else if take(sign: "/") {
      skipWord()
    } else {
      guard let word = word() else { throw .damagedPDF("A value of the PDF is missing.") }
      var ahead = self
      if Self.number(word) != nil, ahead.integer() != nil, ahead.take("R") { self = ahead }
    }
  }

  private mutating func skipValues(until end: String, inside depth: Int) throws(FolioError) {
    while !take(sign: end) { try skipValue(inside: depth + 1) }
  }

  /// To the end of a text whose first parenthesis is behind.
  private mutating func skipText() throws(FolioError) {
    var open = 1
    while open > 0 {
      guard let byte = byte() else { throw .damagedPDF("A text of the PDF has no end.") }
      switch byte {
      case UInt8(ascii: "\\"): place += 1
      case UInt8(ascii: "("): open += 1
      case UInt8(ascii: ")"): open -= 1
      default: break
      }
      place += 1
    }
  }
}
