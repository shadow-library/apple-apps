import Foundation

public enum BookImageType: String, CaseIterable, Sendable {
  case png = "image/png"
  case jpeg = "image/jpeg"
  case webp = "image/webp"
  case gif = "image/gif"
  case heic = "image/heic"

  private static let heicBrands: Set<String> = ["heic", "heix", "mif1", "msf1"]

  public init?(sniffing data: Data) {
    let head = [UInt8](data.prefix(16))
    if head.starts(with: [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]) {
      self = .png
    } else if head.starts(with: [0xFF, 0xD8, 0xFF]) {
      self = .jpeg
    } else if head.starts(with: Array("GIF8".utf8)) {
      self = .gif
    } else if head.count >= 12, head.starts(with: Array("RIFF".utf8)), Array(head[8..<12]) == Array("WEBP".utf8) {
      self = .webp
    } else if head.count >= 12, Array(head[4..<8]) == Array("ftyp".utf8), Self.heicBrands.contains(String(decoding: head[8..<12], as: UTF8.self)) {
      self = .heic
    } else {
      return nil
    }
  }
}
