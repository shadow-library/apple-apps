import Foundation

struct ContractViolation: Error {
  let reason: String
}

enum CatalogJSON {
  static func decode<Value: Decodable>(_ type: Value.Type, from data: Data, document: CatalogDocument, maximumBytes: Int) throws(CatalogError) -> Value {
    guard data.count <= maximumBytes else { throw .tooLarge(document, limit: maximumBytes) }
    do {
      return try JSONDecoder().decode(type, from: data)
    } catch let error as CatalogError {
      throw error
    } catch let violation as ContractViolation {
      throw .malformed(document, violation.reason)
    } catch let error as DecodingError {
      throw .malformed(document, describe(error))
    } catch {
      throw .malformed(document, String(describing: error))
    }
  }

  static func encode<Value: Encodable>(_ value: Value) throws(CatalogError) -> Data {
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
    do {
      return try encoder.encode(value)
    } catch {
      throw .malformed(.index, "a value could not be encoded: \(error)")
    }
  }

  private static func describe(_ error: DecodingError) -> String {
    switch error {
    case .keyNotFound(let key, let context): "\(path(context.codingPath + [key])) is missing"
    case .typeMismatch(_, let context), .valueNotFound(_, let context), .dataCorrupted(let context):
      context.codingPath.isEmpty ? "it is not JSON of the expected shape" : "\(path(context.codingPath)) has the wrong type"
    @unknown default: "it is not JSON of the expected shape"
    }
  }

  private static func path(_ keys: [any CodingKey]) -> String {
    keys.map { $0.intValue.map { "[\($0)]" } ?? $0.stringValue }.joined(separator: ".")
  }
}

/// Elements of a list file are read one by one: an element this version cannot read is left out rather than hiding its neighbours.
struct LenientElement<Element: Decodable>: Decodable {
  let value: Element?

  init(from decoder: any Decoder) throws {
    value = try? Element(from: decoder)
  }
}

/// Text a catalog supplies is shown to the reader, so characters that are invisible or reorder what surrounds them (controls, bidi overrides and isolates,
/// zero-width marks) are removed; a line break or tab survives only in a description and becomes a space elsewhere.
enum CatalogText {
  static func cleaned(_ text: String, multiline: Bool = false) -> String {
    var scalars = String.UnicodeScalarView()
    for scalar in text.unicodeScalars {
      if isInvisible(scalar) { continue }
      guard scalar.properties.generalCategory == .control else {
        scalars.append(scalar)
        continue
      }
      if scalar == "\n" || scalar == "\t" { scalars.append(multiline ? scalar : " ") }
    }
    return String(scalars).trimmingCharacters(in: .whitespacesAndNewlines)
  }

  static func clipped(_ text: String) -> String {
    let clean = cleaned(text)
    guard clean.count > CatalogLimits.errorTextCharacters else { return clean }
    return String(clean.prefix(CatalogLimits.errorTextCharacters)) + "…"
  }

  static func isLanguageTag(_ text: String) -> Bool {
    let bytes = Array(text.utf8)
    return (1...CatalogLimits.languageBytes).contains(bytes.count)
      && bytes.allSatisfy { byte in
        (UInt8(ascii: "a")...UInt8(ascii: "z")).contains(byte) || (UInt8(ascii: "A")...UInt8(ascii: "Z")).contains(byte)
          || (UInt8(ascii: "0")...UInt8(ascii: "9")).contains(byte) || byte == UInt8(ascii: "-")
      }
  }

  private static func isInvisible(_ scalar: Unicode.Scalar) -> Bool {
    switch scalar.value {
    case 0x061C, 0x200B...0x200F, 0x2028, 0x2029, 0x202A...0x202E, 0x2066...0x2069, 0xFEFF: true
    default: false
    }
  }
}

enum CatalogInstant {
  static let latestMillis: Double = 253_402_300_799_999

  static func millis(parsing text: String) -> Int64? {
    let date = (try? Date.ISO8601FormatStyle(includingFractionalSeconds: true).parse(text)) ?? (try? Date.ISO8601FormatStyle().parse(text))
    guard let date else { return nil }
    let millis = (date.timeIntervalSince1970 * 1_000).rounded()
    guard millis.isFinite, (0...Self.latestMillis).contains(millis) else { return nil }
    return Int64(millis)
  }

  /// Whole seconds go through the formatter and the milliseconds are written out, since a fractional `Date` rounds down to the millisecond below.
  static func text(_ millis: Int64) -> String {
    let (seconds, remainder) = millis.quotientAndRemainder(dividingBy: 1_000)
    let (whole, fraction) = remainder < 0 ? (seconds - 1, remainder + 1_000) : (seconds, remainder)
    let stamp = Date(timeIntervalSince1970: TimeInterval(whole)).formatted(Date.ISO8601FormatStyle())
    return stamp.dropLast() + "." + String(1_000 + fraction).dropFirst() + "Z"
  }
}

extension KeyedDecodingContainer {
  func novelID(_ key: Key) throws -> NovelID {
    let text = try decode(String.self, forKey: key)
    guard let id = NovelID(text) else { throw ContractViolation(reason: "\(key.stringValue) is not a novel id") }
    return id
  }

  func chapterID(_ key: Key) throws -> ChapterID {
    let text = try decode(String.self, forKey: key)
    guard let id = ChapterID(text) else { throw ContractViolation(reason: "\(key.stringValue) is not a chapter id") }
    return id
  }

  func optionalChapterID(_ key: Key) throws -> ChapterID? {
    guard try decodeIfPresent(String.self, forKey: key) != nil else { return nil }
    return try chapterID(key)
  }

  func digest(_ key: Key) throws -> ContentDigest {
    let text = try decode(String.self, forKey: key)
    guard let digest = ContentDigest(text.lowercased()) else { throw ContractViolation(reason: "\(key.stringValue) is not a SHA-256") }
    return digest
  }

  func text(_ key: Key, maximumBytes: Int = CatalogLimits.textBytes, multiline: Bool = false) throws -> String {
    guard let text = try optionalText(key, maximumBytes: maximumBytes, multiline: multiline) else { throw ContractViolation(reason: "\(key.stringValue) is missing") }
    return text
  }

  func optionalText(_ key: Key, maximumBytes: Int = CatalogLimits.textBytes, multiline: Bool = false) throws -> String? {
    guard let raw = try decodeIfPresent(String.self, forKey: key) else { return nil }
    guard raw.utf8.count <= maximumBytes else { throw ContractViolation(reason: "\(key.stringValue) is longer than \(maximumBytes) bytes") }
    let text = CatalogText.cleaned(raw, multiline: multiline)
    guard !text.isEmpty else { throw ContractViolation(reason: "\(key.stringValue) is empty") }
    return text
  }

  /// An identifier or open vocabulary value is refused, never cleaned: cleaning could make two different values equal.
  func rawValue(_ key: Key, maximumBytes: Int) throws -> String {
    guard let value = try optionalRawValue(key, maximumBytes: maximumBytes) else { throw ContractViolation(reason: "\(key.stringValue) is missing") }
    return value
  }

  func optionalRawValue(_ key: Key, maximumBytes: Int) throws -> String? {
    guard let value = try decodeIfPresent(String.self, forKey: key) else { return nil }
    guard (1...maximumBytes).contains(value.utf8.count), CatalogText.cleaned(value) == value else {
      throw ContractViolation(reason: "\(key.stringValue) is empty, too long or carries invisible characters")
    }
    return value
  }

  func revision(_ key: Key) throws -> String {
    let revision = try decode(String.self, forKey: key)
    let bytes = Array(revision.utf8)
    guard (1...CatalogLimits.revisionBytes).contains(bytes.count), bytes.allSatisfy({ (0x21...0x7E).contains($0) }) else {
      throw ContractViolation(reason: "\(key.stringValue) is not a revision")
    }
    return revision
  }

  func language(_ key: Key) throws -> String? {
    guard let language = try decodeIfPresent(String.self, forKey: key) else { return nil }
    guard CatalogText.isLanguageTag(language) else { throw ContractViolation(reason: "\(key.stringValue) is not a language tag") }
    return language
  }

  func count(_ key: Key, maximum: Int) throws -> Int {
    guard let count = try optionalCount(key, maximum: maximum) else { throw ContractViolation(reason: "\(key.stringValue) is missing") }
    return count
  }

  func optionalCount(_ key: Key, maximum: Int) throws -> Int? {
    guard let count = try decodeIfPresent(Int.self, forKey: key) else { return nil }
    guard (0...maximum).contains(count) else { throw ContractViolation(reason: "\(key.stringValue) is outside 0 to \(maximum)") }
    return count
  }

  func instant(_ key: Key) throws -> Int64 {
    guard let millis = try optionalInstant(key) else { throw ContractViolation(reason: "\(key.stringValue) is missing") }
    return millis
  }

  func optionalInstant(_ key: Key) throws -> Int64? {
    guard let text = try decodeIfPresent(String.self, forKey: key) else { return nil }
    guard let millis = CatalogInstant.millis(parsing: text) else { throw ContractViolation(reason: "\(key.stringValue) is not an ISO 8601 instant") }
    return millis
  }
}

extension KeyedEncodingContainer {
  mutating func encodeInstant(_ millis: Int64?, forKey key: Key) throws {
    try encodeIfPresent(millis.map(CatalogInstant.text), forKey: key)
  }
}
