import Compression
import Foundation
import ShadowCore

struct ZipLimits: Sendable {
  var entries: Int
  var bytes: Int

  /// One below the highest values the format holds, since those mark a zip64 archive, which `ZipArchive` does not read.
  static let standard = ZipLimits(entries: Int(UInt16.max) - 1, bytes: Int(UInt32.max) - 1)
}

/// When an entry was last changed, in the two-second steps a zip keeps.
struct ZipTime: Sendable, Equatable {
  let date: UInt16
  let time: UInt16

  /// The first day a zip can name, for an archive that is the same whenever it is made.
  static let none = ZipTime(date: 0x0021, time: 0)

  private init(date: UInt16, time: UInt16) {
    self.date = date
    self.time = time
  }

  init(_ date: Date, in zone: TimeZone) {
    let day = CivilDate(date, in: zone)
    guard (1980...2107).contains(day.year) else {
      self = .none
      return
    }
    let seconds = min(max(Int(date.timeIntervalSince(day.date(in: zone))), 0), 24 * 60 * 60 - 1)
    self.init(
      date: UInt16((day.year - 1980) << 9 | day.month << 5 | day.day), time: UInt16((seconds / 3600) << 11 | (seconds / 60 % 60) << 5 | seconds % 60 / 2))
  }
}

/// Writes a zip entry by entry straight to a file, so that an archive is never in memory whole. Text is deflated when that makes it smaller and everything else is
/// stored, names are flagged as UTF-8, and equal input gives equal bytes. A copy of the writer writes to the same file: hand it on, never keep two.
struct ZipWriter: Sendable {
  static let maximumNameBytes = 1024

  private static let localSignature: UInt32 = 0x0403_4B50
  private static let centralSignature: UInt32 = 0x0201_4B50
  private static let endSignature: UInt32 = 0x0605_4B50
  private static let version: UInt16 = 20
  private static let utf8Flag: UInt16 = 0x0800
  private static let endBytes = 22
  private static let centralHeaderBytes = 46
  private static let localHeaderBytes = 30
  private static let writeBytes = 1024 * 1024
  /// Above this, packing a text would hold too much in memory at once, so it is stored.
  private static let maximumPackedBytes = 64 * 1024 * 1024
  private static let textExtensions: Set<String> = ["json", "md", "markdown", "txt", "html", "htm", "css", "csv", "tsv", "svg", "xml", "ics"]

  private let handle: FileHandle
  private let limits: ZipLimits
  private var names = Set<String>()
  private var directory = Data()
  private var offset = 0

  init(creating url: URL, limits: ZipLimits = .standard) throws(FolioError) {
    self.limits = limits
    guard FileManager.default.createFile(atPath: url.path(percentEncoded: false), contents: nil) else { throw FolioError(.backupFile, "The file cannot be created.") }
    do {
      handle = try FileHandle(forWritingTo: url)
    } catch {
      throw .file(error)
    }
  }

  private var finishedBytes: Int { offset + directory.count + Self.endBytes }

  /// Reads the file in place, so its size does not matter to memory. It must not be cut short meanwhile.
  mutating func add(contentsOf url: URL, as name: String, modified: ZipTime = .none) throws(FolioError) {
    let content: Data
    do {
      content = try Data(contentsOf: url, options: .alwaysMapped)
    } catch {
      throw .file(error)
    }
    try add(content, as: name, modified: modified)
  }

  mutating func add(_ content: Data, as name: String, modified: ZipTime = .none) throws(FolioError) {
    let label = Data(name.utf8)
    guard ArchiveName.isSafePath(name), label.count <= Self.maximumNameBytes else { throw FolioError(.archiveName, "\"\(name.prefix(80))\" cannot name a file in an archive.") }
    guard names.insert(name).inserted else { throw FolioError(.archiveName, "\"\(name.prefix(80))\" is in the archive already.") }
    guard names.count <= limits.entries else { throw FolioError(.backupTooLarge, "An archive holds at most \(limits.entries) files.") }
    let packed = Self.isText(name) ? Self.deflate(content) : nil
    let body = packed ?? content
    guard finishedBytes + Self.localHeaderBytes + Self.centralHeaderBytes + 2 * label.count + body.count <= limits.bytes else {
      throw FolioError(.backupTooLarge, "An archive holds at most \(limits.bytes) bytes.")
    }

    var common = Data()
    common.put(Self.version)
    common.put(Self.utf8Flag)
    common.put(UInt16(packed == nil ? 0 : 8))
    common.put(modified.time)
    common.put(modified.date)
    common.put(CRC32.checksum(content))
    common.put(UInt32(body.count))
    common.put(UInt32(content.count))
    common.put(UInt16(label.count))
    common.put(UInt16(0))

    directory.put(Self.centralSignature)
    directory.put(Self.version)
    directory.append(common)
    directory.append(Data(count: 10))
    directory.put(UInt32(offset))
    directory.append(label)

    var header = Data()
    header.put(Self.localSignature)
    header.append(common)
    header.append(label)
    try write(header)
    var start = body.startIndex
    while start < body.endIndex {
      let end = min(start + Self.writeBytes, body.endIndex)
      try write(body[start..<end])
      start = end
    }
  }

  /// Writes the list of entries, without which the file is no archive, waits until all of it is on the disk and returns the file's size.
  mutating func finish() throws(FolioError) -> Int {
    let start = offset
    var end = Data()
    end.put(Self.endSignature)
    end.put(UInt32(0))
    end.put(UInt16(names.count))
    end.put(UInt16(names.count))
    end.put(UInt32(directory.count))
    end.put(UInt32(start))
    end.put(UInt16(0))
    try write(directory)
    try write(end)
    do {
      try handle.synchronize()
      try handle.close()
    } catch {
      throw .file(error)
    }
    return offset
  }

  private mutating func write(_ data: Data) throws(FolioError) {
    do {
      try handle.write(contentsOf: data)
    } catch {
      throw .file(error)
    }
    offset += data.count
  }

  private static func isText(_ name: String) -> Bool {
    guard let dot = name.lastIndex(of: ".") else { return false }
    return textExtensions.contains(name[name.index(after: dot)...].lowercased())
  }

  /// Raw DEFLATE, which the Compression framework calls zlib; nil when the result would not be smaller.
  private static func deflate(_ content: Data) -> Data? {
    guard (1...maximumPackedBytes).contains(content.count) else { return nil }
    var packed = Data(count: content.count)
    let written = packed.withUnsafeMutableBytes { destination in
      content.withUnsafeBytes { source in
        guard let target = destination.bindMemory(to: UInt8.self).baseAddress, let origin = source.bindMemory(to: UInt8.self).baseAddress else { return 0 }
        return compression_encode_buffer(target, destination.count, origin, source.count, nil, COMPRESSION_ZLIB)
      }
    }
    return (1..<content.count).contains(written) ? packed.prefix(written) : nil
  }
}

extension Data {
  fileprivate mutating func put(_ value: some FixedWidthInteger) {
    Swift.withUnsafeBytes(of: value.littleEndian) { append(contentsOf: $0) }
  }
}
