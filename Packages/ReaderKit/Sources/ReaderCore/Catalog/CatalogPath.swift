import Foundation

/// A path inside a catalog, relative to its base: segments of unreserved URL characters only, so nothing can name a scheme, a host, a parent
/// directory, a query or a percent-encoded escape, and resolving it can never leave the catalog.
public struct CatalogPath: Hashable, Comparable, Sendable, Codable, CustomStringConvertible {
  public let text: String

  public init?(_ text: String) {
    let bytes = Array(text.utf8)
    guard (1...CatalogLimits.pathBytes).contains(bytes.count), bytes.allSatisfy(Self.isAllowed) else { return nil }
    let segments = text.split(separator: "/", omittingEmptySubsequences: false)
    guard segments.allSatisfy({ !$0.isEmpty && $0 != "." && $0 != ".." }) else { return nil }
    self.text = text
  }

  public init(from decoder: any Decoder) throws {
    let text = try decoder.singleValueContainer().decode(String.self)
    guard let path = CatalogPath(text) else { throw CatalogError.unsafePath(text) }
    self = path
  }

  public func encode(to encoder: any Encoder) throws {
    var container = encoder.singleValueContainer()
    try container.encode(text)
  }

  public var description: String { text }

  public var isZip: Bool { text.lowercased().hasSuffix(".zip") }

  public static func < (lhs: CatalogPath, rhs: CatalogPath) -> Bool {
    lhs.text.utf8.lexicographicallyPrecedes(rhs.text.utf8)
  }

  private static func isAllowed(_ byte: UInt8) -> Bool {
    switch byte {
    case UInt8(ascii: "a")...UInt8(ascii: "z"), UInt8(ascii: "A")...UInt8(ascii: "Z"), UInt8(ascii: "0")...UInt8(ascii: "9"): true
    case UInt8(ascii: "-"), UInt8(ascii: "."), UInt8(ascii: "_"), UInt8(ascii: "~"), UInt8(ascii: "/"): true
    default: false
    }
  }
}
