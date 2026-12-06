import Compression
import Foundation
import ShadowCore

struct TestZipEntry {
  enum Method {
    case stored
    case deflated
  }

  let name: String
  let data: Data
  var method = Method.stored
  var isSymbolicLink = false
}

/// ReaderCore cannot link NovelForgeCore's `ZipWriter`, so tests write their own archives: stored or raw-deflated entries, no zip64.
enum TestZip {
  static func write(_ entries: [TestZipEntry]) throws -> Data {
    var archive = Data()
    var directory = Data()
    for entry in entries {
      let name = Data(entry.name.utf8)
      let body = entry.method == .deflated ? try deflate(entry.data) : entry.data
      let method: UInt16 = entry.method == .deflated ? 8 : 0
      let crc = CRC32.checksum(entry.data)
      let offset = UInt32(archive.count)
      archive.append(le32: 0x0403_4B50)
      archive.append(le16: 20)
      archive.append(le16: 0x0800)
      archive.append(le16: method)
      archive.append(le16: 0)
      archive.append(le16: 0x0021)
      archive.append(le32: crc)
      archive.append(le32: UInt32(body.count))
      archive.append(le32: UInt32(entry.data.count))
      archive.append(le16: UInt16(name.count))
      archive.append(le16: 0)
      archive.append(name)
      archive.append(body)

      directory.append(le32: 0x0201_4B50)
      directory.append(le16: entry.isSymbolicLink ? 0x031E : 20)
      directory.append(le16: 20)
      directory.append(le16: 0x0800)
      directory.append(le16: method)
      directory.append(le16: 0)
      directory.append(le16: 0x0021)
      directory.append(le32: crc)
      directory.append(le32: UInt32(body.count))
      directory.append(le32: UInt32(entry.data.count))
      directory.append(le16: UInt16(name.count))
      directory.append(le16: 0)
      directory.append(le16: 0)
      directory.append(le16: 0)
      directory.append(le16: 0)
      directory.append(le32: entry.isSymbolicLink ? UInt32(0o120777) << 16 : 0)
      directory.append(le32: offset)
      directory.append(name)
    }
    let directoryOffset = UInt32(archive.count)
    archive.append(directory)
    archive.append(le32: 0x0605_4B50)
    archive.append(le16: 0)
    archive.append(le16: 0)
    archive.append(le16: UInt16(entries.count))
    archive.append(le16: UInt16(entries.count))
    archive.append(le32: UInt32(directory.count))
    archive.append(le32: directoryOffset)
    archive.append(le16: 0)
    return archive
  }

  private static func deflate(_ data: Data) throws -> Data {
    guard !data.isEmpty else { return Data([0x03, 0x00]) }
    let capacity = data.count + 1_024
    var output = Data(count: capacity)
    let written = output.withUnsafeMutableBytes { destination in
      data.withUnsafeBytes { source in
        guard let target = destination.bindMemory(to: UInt8.self).baseAddress, let origin = source.bindMemory(to: UInt8.self).baseAddress else { return 0 }
        return compression_encode_buffer(target, capacity, origin, data.count, nil, COMPRESSION_ZLIB)
      }
    }
    guard written > 0 else { throw ReaderFixtureError(description: "deflate failed") }
    return output.prefix(written)
  }
}

extension Data {
  fileprivate mutating func append(le16 value: UInt16) {
    append(contentsOf: [UInt8(value & 0xFF), UInt8(value >> 8)])
  }

  fileprivate mutating func append(le32 value: UInt32) {
    append(le16: UInt16(value & 0xFFFF))
    append(le16: UInt16(value >> 16))
  }
}
