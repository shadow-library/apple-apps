import ShadowCore

/// An item's place in a list the owner orders, as a fractional index: ranks compare by their bytes, and a rank can always be made between any two, so
/// moving an item rewrites only that item's rank and two devices reordering at once both keep their move. Digits are `0-9A-Za-z` and the last is never
/// `0`, which keeps room below every rank. Two items given the same rank on two devices are ordered by id.
public struct ListRank: Hashable, Sendable, Comparable, StoredValue, CustomStringConvertible {
  public static let maximumLength = 64

  public let text: String

  public init?(_ text: String) {
    let bytes = Array(text.utf8)
    guard (1...Self.maximumLength).contains(bytes.count), bytes.allSatisfy(Self.isDigit), bytes.last != UInt8(ascii: "0") else { return nil }
    self.text = text
  }

  public init?(stored: JSONValue) {
    guard let text = stored.stringValue else { return nil }
    self.init(text)
  }

  public var stored: JSONValue { .string(text) }

  public var description: String { text }

  public static func < (lhs: ListRank, rhs: ListRank) -> Bool {
    lhs.text.utf8.lexicographicallyPrecedes(rhs.text.utf8)
  }

  private static func isDigit(_ byte: UInt8) -> Bool {
    (UInt8(ascii: "0")...UInt8(ascii: "9")).contains(byte) || (UInt8(ascii: "A")...UInt8(ascii: "Z")).contains(byte)
      || (UInt8(ascii: "a")...UInt8(ascii: "z")).contains(byte)
  }
}
