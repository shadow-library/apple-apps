import Foundation
import ShadowCore
import ShadowSync

public protocol ReaderValue: Sendable, Equatable {
  init?(stored: JSONValue)
  var stored: JSONValue { get }
}

extension String: ReaderValue {
  public init?(stored: JSONValue) {
    guard let text = stored.stringValue else { return nil }
    self = text
  }

  public var stored: JSONValue { .string(self) }
}

extension Int: ReaderValue {
  public init?(stored: JSONValue) {
    guard let number = stored.intValue, let value = Int(exactly: number) else { return nil }
    self = value
  }

  public var stored: JSONValue { .int(Int64(self)) }
}

extension Int64: ReaderValue {
  public init?(stored: JSONValue) {
    guard let number = stored.intValue else { return nil }
    self = number
  }

  public var stored: JSONValue { .int(self) }
}

extension Bool: ReaderValue {
  public init?(stored: JSONValue) {
    guard let flag = stored.boolValue else { return nil }
    self = flag
  }

  public var stored: JSONValue { .bool(self) }
}

extension UUID: ReaderValue {
  public init?(stored: JSONValue) {
    guard let text = stored.stringValue, let id = UUID(uuidString: text), id.lowercasedString.utf8.elementsEqual(text.utf8) else { return nil }
    self = id
  }

  public var stored: JSONValue { .string(lowercasedString) }
}

extension BlobID: ReaderValue {
  public init?(stored: JSONValue) {
    guard let text = stored.stringValue else { return nil }
    self.init(text)
  }

  public var stored: JSONValue { .string(description) }
}

extension Array: ReaderValue where Element: ReaderValue {
  public init?(stored: JSONValue) {
    guard let elements = stored.arrayValue else { return nil }
    let values = elements.compactMap(Element.init(stored:))
    guard values.count == elements.count else { return nil }
    self = values
  }

  public var stored: JSONValue { .array(map(\.stored)) }
}

public enum ReaderChoice<Value: RawRepresentable & CaseIterable & Hashable & Sendable>: Hashable, Sendable, ReaderValue where Value.RawValue == String {
  case known(Value)
  case unknown(String)

  public init(rawValue: String) {
    guard let match = Value.allCases.first(where: { $0.rawValue.utf8.elementsEqual(rawValue.utf8) }) else {
      self = .unknown(rawValue)
      return
    }
    self = .known(match)
  }

  public init?(stored: JSONValue) {
    guard let text = stored.stringValue else { return nil }
    self.init(rawValue: text)
  }

  public var rawValue: String {
    switch self {
    case .known(let value): value.rawValue
    case .unknown(let text): text
    }
  }

  public var known: Value? {
    guard case .known(let value) = self else { return nil }
    return value
  }

  public var stored: JSONValue { .string(rawValue) }
}

enum IdentifierText {
  static let maximumBytes = 256

  static func canonical(_ text: String) -> String? {
    let normalized = text.precomposedStringWithCanonicalMapping
    guard (1...maximumBytes).contains(normalized.utf8.count), normalized.unicodeScalars.allSatisfy({ $0.properties.generalCategory != .control }) else {
      return nil
    }
    return normalized
  }

  static func stored(_ json: JSONValue) -> String? {
    guard let text = json.stringValue, let canonical = canonical(text), canonical.utf8.elementsEqual(text.utf8) else { return nil }
    return text
  }
}

public struct NovelID: Hashable, Comparable, Sendable, ReaderValue, CustomStringConvertible {
  private static let uuidLength = 36

  public let text: String

  public init?(_ text: String) {
    guard let canonical = IdentifierText.canonical(text) else { return nil }
    self.text = Self.foldingUUID(canonical)
  }

  public init?(stored: JSONValue) {
    guard let text = IdentifierText.stored(stored), Self.foldingUUID(text).utf8.elementsEqual(text.utf8) else { return nil }
    self.text = text
  }

  /// Novel Forge writes `<slug>-<uuid>`; any spelling of the UUID part names the same novel.
  private static func foldingUUID(_ text: String) -> String {
    if UUID(uuidString: text) != nil { return text.lowercased() }
    let suffix = text.suffix(uuidLength)
    guard suffix.count == uuidLength, UUID(uuidString: String(suffix)) != nil, text.dropLast(uuidLength).last == "-" else { return text }
    return text.dropLast(uuidLength) + suffix.lowercased()
  }

  public var stored: JSONValue { .string(text) }

  public var description: String { text }

  public static func < (lhs: NovelID, rhs: NovelID) -> Bool {
    lhs.text.utf8.lexicographicallyPrecedes(rhs.text.utf8)
  }
}

public struct ChapterID: Hashable, Comparable, Sendable, ReaderValue, CustomStringConvertible {
  public let text: String

  public init?(_ text: String) {
    guard let canonical = IdentifierText.canonical(text) else { return nil }
    self.text = canonical
  }

  public init?(stored: JSONValue) {
    guard let text = IdentifierText.stored(stored) else { return nil }
    self.text = text
  }

  public var stored: JSONValue { .string(text) }

  public var description: String { text }

  public static func < (lhs: ChapterID, rhs: ChapterID) -> Bool {
    lhs.text.utf8.lexicographicallyPrecedes(rhs.text.utf8)
  }
}

enum LowerHex {
  static func matches(_ text: String, lengths: ClosedRange<Int>) -> Bool {
    let bytes = Array(text.utf8)
    return lengths.contains(bytes.count) && bytes.allSatisfy { (UInt8(ascii: "0")...UInt8(ascii: "9")).contains($0) || (UInt8(ascii: "a")...UInt8(ascii: "f")).contains($0) }
  }
}

public struct ContentDigest: Hashable, Comparable, Sendable, ReaderValue, CustomStringConvertible {
  public static let length = 64

  public let hex: String

  public init?(_ hex: String) {
    guard LowerHex.matches(hex, lengths: Self.length...Self.length) else { return nil }
    self.hex = hex
  }

  public init?(stored: JSONValue) {
    guard let text = stored.stringValue else { return nil }
    self.init(text)
  }

  public var stored: JSONValue { .string(hex) }

  public var description: String { hex }

  public static func < (lhs: ContentDigest, rhs: ContentDigest) -> Bool {
    lhs.hex.utf8.lexicographicallyPrecedes(rhs.hex.utf8)
  }
}

public struct ParagraphHash: Hashable, Sendable, ReaderValue, CustomStringConvertible {
  public static let lengths = 8...64

  public let hex: String

  public init?(_ hex: String) {
    guard LowerHex.matches(hex, lengths: Self.lengths) else { return nil }
    self.hex = hex
  }

  public init?(stored: JSONValue) {
    guard let text = stored.stringValue else { return nil }
    self.init(text)
  }

  public var stored: JSONValue { .string(hex) }

  public var description: String { hex }
}

/// Millionths, since synced JSON holds no floating-point numbers.
public struct ReadingFraction: Hashable, Comparable, Sendable, ReaderValue {
  public static let scale = 1_000_000
  public static let start = ReadingFraction(validated: 0)
  public static let end = ReadingFraction(validated: scale)

  public let millionths: Int

  public init?(millionths: Int) {
    guard (0...Self.scale).contains(millionths) else { return nil }
    self.millionths = millionths
  }

  public init(clamping value: Double) {
    guard value.isFinite else {
      self = .start
      return
    }
    millionths = Int((min(max(value, 0), 1) * Double(Self.scale)).rounded())
  }

  private init(validated millionths: Int) {
    self.millionths = millionths
  }

  public init?(stored: JSONValue) {
    guard let number = Int(stored: stored) else { return nil }
    self.init(millionths: number)
  }

  public var stored: JSONValue { millionths.stored }

  public var value: Double { Double(millionths) / Double(Self.scale) }

  public static func < (lhs: ReadingFraction, rhs: ReadingFraction) -> Bool {
    lhs.millionths < rhs.millionths
  }
}

public struct SourceURL: Hashable, Sendable, ReaderValue, CustomStringConvertible {
  public let text: String

  public init?(_ text: String) {
    guard let url = URL(string: text), let scheme = url.scheme?.lowercased(), ["https", "http"].contains(scheme), let host = url.host(), !host.isEmpty,
      url.user() == nil, url.password() == nil, url.query() == nil, url.fragment() == nil
    else { return nil }
    self.text = text
  }

  public init?(stored: JSONValue) {
    guard let text = stored.stringValue else { return nil }
    self.init(text)
  }

  public var stored: JSONValue { .string(text) }

  public var url: URL? { URL(string: text) }

  public var description: String { text }

  /// Byte for byte: Swift strings that differ only in Unicode normalization are equal, yet can name two places.
  public static func == (lhs: SourceURL, rhs: SourceURL) -> Bool {
    lhs.text.utf8.elementsEqual(rhs.text.utf8)
  }
}
