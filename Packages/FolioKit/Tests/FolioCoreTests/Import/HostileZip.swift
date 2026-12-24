import Foundation
import ShadowCore

/// An archive written byte by byte, for names and sizes no honest writer gives.
struct HostileZip {
  private var body = Data()
  private var directory = Data()
  private var count: UInt16 = 0

  mutating func add(_ content: Data, as name: String, claiming size: Int? = nil, isLink: Bool = false, isDamaged: Bool = false) {
    let name = Data(name.utf8)
    let crc = CRC32.checksum(content) ^ (isDamaged ? 1 : 0)
    let offset = UInt32(body.count)
    var common = Data()
    common.put(UInt16(0x0800), UInt16(0), UInt16(0), UInt16(0x21))
    common.put(crc, UInt32(size ?? content.count), UInt32(size ?? content.count))
    common.put(UInt16(name.count), UInt16(0))
    body.put(UInt32(0x0403_4b50))
    body.put(UInt16(20))
    body += common + name + content
    directory.put(UInt32(0x0201_4b50))
    directory.put(UInt16(3 << 8 | 20), UInt16(20))
    directory += common
    directory.put(UInt16(0), UInt16(0), UInt16(0))
    directory.put(isLink ? UInt32(0o120777) << 16 : UInt32(0o100644) << 16, offset)
    directory += name
    count += 1
  }

  mutating func add(_ text: String, as name: String, claiming size: Int? = nil, isLink: Bool = false, isDamaged: Bool = false) {
    add(Data(text.utf8), as: name, claiming: size, isLink: isLink, isDamaged: isDamaged)
  }

  var data: Data {
    var data = body + directory
    data.put(UInt32(0x0605_4b50))
    data.put(UInt16(0), UInt16(0), count, count)
    data.put(UInt32(directory.count), UInt32(body.count))
    data.put(UInt16(0))
    return data
  }
}

extension Data {
  fileprivate mutating func put<Number: FixedWidthInteger>(_ numbers: Number...) {
    for number in numbers { Swift.withUnsafeBytes(of: number.littleEndian) { append(contentsOf: $0) } }
  }
}
