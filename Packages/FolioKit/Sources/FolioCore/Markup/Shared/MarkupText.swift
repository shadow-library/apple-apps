import Foundation

/// The text of a file in whatever encoding it was saved.
public enum MarkupText {
  /// UTF-8 or UTF-16, with a byte order mark or without; the encoding a web page names in its head; and Windows' Latin letters for older files.
  public static func decode(_ data: Data) throws(FolioError) -> String {
    let bytes = [UInt8](data)
    if bytes.starts(with: [0xEF, 0xBB, 0xBF]) { return String(decoding: bytes[3...], as: UTF8.self) }
    if bytes.starts(with: [0xFF, 0xFE]) { return wide(bytes[2...], isBigEndian: false) }
    if bytes.starts(with: [0xFE, 0xFF]) { return wide(bytes[2...], isBigEndian: true) }
    let head = bytes.prefix(4096)
    if head.contains(0) {
      guard let isBigEndian = byteOrder(head) else { throw FolioError(.markupUnreadable, "The data is no text.") }
      return wide(bytes[...], isBigEndian: isBigEndian)
    }
    if let text = String(data: data, encoding: .utf8) { return text }
    if let name = declaredEncoding(head), let encoding = encodings[name], let text = String(data: data, encoding: encoding) { return text }
    // Half a character at the end of a cut file, or one damaged letter, is no reason to read all the others wrongly.
    if isMostlyWide(bytes) { return String(decoding: bytes, as: UTF8.self) }
    let controls = head.count { $0 < 0x20 && !MarkupByte.isWhitespace($0) }
    guard controls * 50 <= head.count else { throw FolioError(.markupUnreadable, "The data is no text.") }
    return latin(bytes)
  }

  private static func wide(_ bytes: ArraySlice<UInt8>, isBigEndian: Bool) -> String {
    var units = [UInt16]()
    units.reserveCapacity(bytes.count / 2)
    var index = bytes.startIndex
    while index + 1 < bytes.endIndex {
      let (first, second) = (UInt16(bytes[index]), UInt16(bytes[index + 1]))
      units.append(isBigEndian ? first << 8 | second : second << 8 | first)
      index += 2
    }
    return String(decoding: units, as: UTF16.self)
  }

  /// Tells UTF-16 without a mark by where the zeros of its ASCII letters stand; nil when the zeros are those of no text.
  private static func byteOrder(_ head: ArraySlice<UInt8>) -> Bool? {
    var zeros = (even: 0, odd: 0)
    for (index, byte) in head.enumerated() where byte == 0 { if index % 2 == 0 { zeros.even += 1 } else { zeros.odd += 1 } }
    if zeros.odd > head.count / 8, zeros.even * 20 < zeros.odd { return false }
    return zeros.even > head.count / 8 && zeros.odd * 20 < zeros.even ? true : nil
  }

  /// Whether nearly all of what is no ASCII is well-formed UTF-8.
  private static func isMostlyWide(_ bytes: [UInt8]) -> Bool {
    var (good, bad, index) = (0, 0, 0)
    while index < bytes.count {
      let first = bytes[index]
      let length = first < 0x80 ? 1 : first >= 0xC2 && first < 0xE0 ? 2 : first >= 0xE0 && first < 0xF0 ? 3 : first >= 0xF0 && first < 0xF5 ? 4 : 0
      if length > 0, index + length <= bytes.count, bytes[(index + 1)..<(index + length)].allSatisfy({ $0 & 0xC0 == 0x80 }) {
        if length > 1 { good += 1 }
        index += length
      } else {
        bad += 1
        index += 1
      }
    }
    return good > bad * 8
  }

  private static func latin(_ bytes: [UInt8]) -> String {
    let high = CharacterReference.windows.compactMap(\.unicodeScalars.first)
    var text = String.UnicodeScalarView()
    for byte in bytes { text.append(byte >= 0x80 && byte < 0xA0 && Int(byte - 0x80) < high.count ? high[Int(byte - 0x80)] : Unicode.Scalar(byte)) }
    return String(text)
  }

  private static let encodings: [String: String.Encoding] = [
    "windows-1250": .windowsCP1250, "windows-1251": .windowsCP1251, "windows-1253": .windowsCP1253, "windows-1254": .windowsCP1254, "iso-8859-2": .isoLatin2,
    "iso-8859-9": .windowsCP1254, "shift_jis": .shiftJIS, "shift-jis": .shiftJIS, "euc-jp": .japaneseEUC, "macintosh": .macOSRoman,
  ]

  /// The name after `charset=` or `encoding=` at the start of a page.
  private static func declaredEncoding(_ head: ArraySlice<UInt8>) -> String? {
    let bytes = Array(head)
    for index in bytes.indices {
      let start = MarkupByte.has("charset=", at: index, in: bytes) ? index + 8 : MarkupByte.has("encoding=", at: index, in: bytes) ? index + 9 : nil
      guard let start else { continue }
      let name = bytes[start...].drop { $0 == UInt8(ascii: "\"") || $0 == UInt8(ascii: "'") }.prefix {
        MarkupByte.isAlphanumeric($0) || $0 == UInt8(ascii: "-") || $0 == UInt8(ascii: "_")
      }
      return String(decoding: name, as: UTF8.self).lowercased()
    }
    return nil
  }
}
