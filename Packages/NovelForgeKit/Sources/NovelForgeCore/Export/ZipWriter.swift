import Compression
import Foundation
import ShadowCore

struct ZipEntry: Sendable, Equatable {
  let name: String
  let data: Data
}

struct ZipLimits: Sendable {
  var entries: Int
  var bytes: Int

  static let standard = ZipLimits(entries: Int(UInt16.max), bytes: Int(UInt32.max) - 1)
}

/// A zip without zip64: JSON, Markdown and text entries deflated (method 8) when that is smaller, every other entry stored (method 0), names flagged as UTF-8 and the DOS epoch as its time, so equal input is equal bytes.
enum ZipWriter {
  private static let localSignature: UInt32 = 0x0403_4B50
  private static let centralSignature: UInt32 = 0x0201_4B50
  private static let endSignature: UInt32 = 0x0605_4B50
  private static let version: UInt16 = 20
  private static let utf8Flag: UInt16 = 0x0800
  private static let dosTime: UInt16 = 0
  private static let dosDate: UInt16 = 0x0021
  private static let stored: UInt16 = 0
  private static let deflated: UInt16 = 8
  private static let compressibleExtensions: Set<String> = ["json", "md", "txt"]
  private static let localHeaderBytes = 30
  private static let centralHeaderBytes = 46
  private static let endBytes = 22

  static func write(_ entries: [ZipEntry], limits: ZipLimits = .standard) throws(ExportError) -> Data {
    guard entries.count <= limits.entries else { throw .archiveTooManyEntries(count: entries.count) }
    let named = try entries.map { entry throws(ExportError) in (entry: entry, name: Array(entry.name.utf8)) }
    var seen = Set<[UInt8]>()
    var total = endBytes
    var payloads = [Payload]()
    for (entry, name) in named {
      guard !name.isEmpty, name.count <= Int(UInt16.max) else { throw .archiveNameInvalid(entry.name) }
      guard seen.insert(name).inserted else { throw .archiveDuplicateName(entry.name) }
      guard entry.data.count <= limits.bytes else { throw .archiveEntryTooLarge(name: entry.name, bytes: entry.data.count) }
      let payload = payload(of: entry)
      payloads.append(payload)
      total += localHeaderBytes + centralHeaderBytes + 2 * name.count + payload.data.count
      guard total <= limits.bytes else { throw .archiveTooLarge(bytes: total) }
    }

    var output = Data()
    output.reserveCapacity(total)
    var locals = [UInt32]()
    var checksums = [UInt32]()
    for (index, (entry, name)) in named.enumerated() {
      let payload = payloads[index]
      locals.append(UInt32(output.count))
      let checksum = CRC32.checksum(entry.data)
      checksums.append(checksum)
      output.put(localSignature)
      output.put(version)
      output.put(utf8Flag)
      output.put(payload.method)
      output.put(dosTime)
      output.put(dosDate)
      output.put(checksum)
      output.put(UInt32(payload.data.count))
      output.put(UInt32(entry.data.count))
      output.put(UInt16(name.count))
      output.put(UInt16(0))
      output.append(contentsOf: name)
      output.append(payload.data)
    }

    let directory = output.count
    for (index, (entry, name)) in named.enumerated() {
      output.put(centralSignature)
      output.put(version)
      output.put(version)
      output.put(utf8Flag)
      output.put(payloads[index].method)
      output.put(dosTime)
      output.put(dosDate)
      output.put(checksums[index])
      output.put(UInt32(payloads[index].data.count))
      output.put(UInt32(entry.data.count))
      output.put(UInt16(name.count))
      output.put(UInt16(0))
      output.put(UInt16(0))
      output.put(UInt16(0))
      output.put(UInt16(0))
      output.put(UInt32(0))
      output.put(locals[index])
      output.append(contentsOf: name)
    }

    let directorySize = output.count - directory
    output.put(endSignature)
    output.put(UInt16(0))
    output.put(UInt16(0))
    output.put(UInt16(named.count))
    output.put(UInt16(named.count))
    output.put(UInt32(directorySize))
    output.put(UInt32(directory))
    output.put(UInt16(0))
    return output
  }

  private struct Payload {
    let method: UInt16
    let data: Data
  }

  private static func payload(of entry: ZipEntry) -> Payload {
    let ext = entry.name.split(separator: ".").last.map { $0.lowercased() } ?? ""
    guard !entry.data.isEmpty, compressibleExtensions.contains(ext), let packed = deflate(entry.data) else { return Payload(method: stored, data: entry.data) }
    return Payload(method: deflated, data: packed)
  }

  private static func deflate(_ data: Data) -> Data? {
    var buffer = [UInt8](repeating: 0, count: data.count)
    let source = [UInt8](data)
    let written = compression_encode_buffer(&buffer, buffer.count, source, source.count, nil, COMPRESSION_ZLIB)
    guard written > 0, written < data.count else { return nil }
    return Data(buffer[..<written])
  }
}

extension Data {
  fileprivate mutating func put<Value: FixedWidthInteger>(_ value: Value) {
    Swift.withUnsafeBytes(of: value.littleEndian) { append(contentsOf: $0) }
  }
}
