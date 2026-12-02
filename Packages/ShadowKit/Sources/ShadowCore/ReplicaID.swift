import Foundation

public struct ReplicaID: Hashable, Comparable, Sendable, Codable, CustomStringConvertible, LosslessStringConvertible {
  public let uuid: UUID

  public init(_ uuid: UUID) {
    self.uuid = uuid
  }

  public init?(_ description: String) {
    var text = description
    guard let replica = text.withUTF8(Self.init(canonical:)) else { return nil }
    self = replica
  }

  init?(canonical bytes: UnsafeBufferPointer<UInt8>) {
    guard bytes.count == 36 else { return nil }
    var value: uuid_t = (0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0)
    let parsed = withUnsafeMutableBytes(of: &value) { octets in
      var octet = 0
      var index = 0
      while index < bytes.count {
        if index == 8 || index == 13 || index == 18 || index == 23 {
          guard bytes[index] == 0x2D else { return false }
          index += 1
          continue
        }
        guard let high = CanonicalHex.digit(bytes[index]), let low = CanonicalHex.digit(bytes[index + 1]) else { return false }
        octets[octet] = high << 4 | low
        octet += 1
        index += 2
      }
      return true
    }
    guard parsed else { return nil }
    uuid = UUID(uuid: value)
  }

  public var description: String {
    uuid.uuidString.lowercased()
  }

  public static func < (lhs: ReplicaID, rhs: ReplicaID) -> Bool {
    lhs.description.utf8.lexicographicallyPrecedes(rhs.description.utf8)
  }

  public init(from decoder: any Decoder) throws {
    let container = try decoder.singleValueContainer()
    let text = try container.decode(String.self)
    guard let replica = ReplicaID(text) else {
      throw DecodingError.dataCorruptedError(in: container, debugDescription: "Replica id must be a canonical lower-case UUID")
    }
    self = replica
  }

  public func encode(to encoder: any Encoder) throws {
    var container = encoder.singleValueContainer()
    try container.encode(description)
  }
}

enum CanonicalHex {
  static func digit(_ byte: UInt8) -> UInt8? {
    switch byte {
    case 0x30...0x39: byte - 0x30
    case 0x61...0x66: byte - 0x61 + 10
    default: nil
    }
  }
}
