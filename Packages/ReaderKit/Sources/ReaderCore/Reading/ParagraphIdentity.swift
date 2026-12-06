import CryptoKit
import Foundation

public struct ParagraphIdentity: Hashable, Sendable {
  public let index: Int
  public let hash: ParagraphHash
  public let blockIndex: Int
  public let characterCount: Int

  public init(index: Int, hash: ParagraphHash, blockIndex: Int, characterCount: Int) {
    self.index = index
    self.hash = hash
    self.blockIndex = blockIndex
    self.characterCount = characterCount
  }
}

extension ParagraphHash {
  private static let domain = "com.shadow.library.readercore.paragraph"
  private static let byteCount = 8
  private static let digits = Array("0123456789abcdef".utf8)

  public static func normalizedText(_ text: String) -> String {
    var collapsed = ""
    var pendingSpace = false
    for character in text.precomposedStringWithCanonicalMapping {
      if character.isWhitespace {
        pendingSpace = !collapsed.isEmpty
        continue
      }
      if pendingSpace { collapsed.append(" ") }
      pendingSpace = false
      collapsed.append(character)
    }
    return collapsed
  }

  public static func of(_ text: String) -> ParagraphHash {
    var input = Data(domain.utf8)
    input.append(0)
    input.append(Data(normalizedText(text).utf8))
    var hex = [UInt8]()
    for byte in SHA256.hash(data: input).prefix(byteCount) { hex.append(contentsOf: [digits[Int(byte >> 4)], digits[Int(byte & 0x0F)]]) }
    guard let hash = ParagraphHash(String(decoding: hex, as: UTF8.self)) else { preconditionFailure("a lowercase hex digest is always a valid paragraph hash") }
    return hash
  }
}
