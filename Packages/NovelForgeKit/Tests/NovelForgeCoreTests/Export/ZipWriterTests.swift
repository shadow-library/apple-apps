import Foundation
import ShadowCore
import Testing

@testable import NovelForgeCore

@Suite("Zip writer", TestTimeLimit.quick)
struct ZipWriterTests {
  private func entry(_ name: String, _ text: String) -> ZipEntry { ZipEntry(name: name, data: Data(text.utf8)) }

  @Test func shouldComputeTheStandardCRC32CheckValue() {
    #expect(CRC32.checksum(Data("123456789".utf8)) == 0xCBF4_3926)
    #expect(CRC32.checksum(Data()) == 0)
  }

  @Test func shouldReadBackWhatItWrote() throws {
    let entries = [entry("chapters/0001.md", "One."), entry("empty.md", ""), entry("日本語/ünï 🌊.md", "Text"), entry("manifest.json", "{}")]
    #expect(try ZipReading.entries(ZipWriter.write(entries)) == entries)
  }

  @Test func shouldDeflateTextEntriesAndStoreTheRest() throws {
    let text = entry("chapters/0001.md", String(repeating: "The tide came in. ", count: 2000))
    let json = entry("manifest.json", String(repeating: "{\"a\": 1}\n", count: 500))
    let image = ZipEntry(name: "images/cover.jpg", data: Data(String(repeating: "x", count: 4000).utf8))
    let tiny = entry("empty.md", "")
    let archive = try ZipWriter.write([text, json, image, tiny])
    #expect(try ZipReading.entries(archive) == [text, json, image, tiny])
    #expect(archive.count < (text.data.count + json.data.count) / 5 + image.data.count + 1000)
    let methods = try Self.methods(archive)
    #expect(methods == [8, 8, 0, 0])
  }

  @Test func shouldStoreATextEntryThatDoesNotShrink() throws {
    let random = ZipEntry(name: "noise.txt", data: Data((0..<64).map { UInt8(truncatingIfNeeded: $0 &* 197 &+ 31) }))
    let archive = try ZipWriter.write([random])
    #expect(try Self.methods(archive) == [0])
    #expect(try ZipReading.entries(archive) == [random])
  }

  @Test func shouldBeReadByTheSharedZipArchiveReader() throws {
    let entries = [entry("project.json", String(repeating: "{\"record\": true}\n", count: 400)), entry("blobs/a.png", "png")]
    let archive = try ZipArchive(ZipWriter.write(entries), maximumEntries: 10)
    for item in entries {
      let found = try #require(archive.entries[item.name])
      #expect(try archive.contents(of: found, maximumBytes: 1 << 20) == item.data)
    }
  }

  @Test func shouldWriteAnEmptyArchiveAsOneEndRecord() throws {
    let archive = try ZipWriter.write([])
    #expect(archive.count == 22)
    #expect(try ZipReading.entries(archive).isEmpty)
  }

  @Test func shouldWriteTheSameBytesForTheSameEntries() throws {
    let entries = (1...40).map { entry("chapters/\(String(format: "%04d", $0)).md", String(repeating: "Line \($0).\n", count: $0)) }
    #expect(try ZipWriter.write(entries) == ZipWriter.write(entries))
  }

  @Test func shouldKeepEntryOrderAndRawBytes() throws {
    let binary = ZipEntry(name: "b.bin", data: Data((0...255).map(UInt8.init)))
    let entries = [entry("z.md", "z"), binary, entry("a.md", "a")]
    #expect(try ZipReading.entries(ZipWriter.write(entries)).map(\.name) == ["z.md", "b.bin", "a.md"])
    #expect(try ZipReading.entries(ZipWriter.write(entries))[1] == binary)
  }

  @Test func shouldRefuseMoreEntriesThanAPlainArchiveHolds() throws {
    let tooMany = (0..<65536).map { ZipEntry(name: "f\($0)", data: Data()) }
    #expect(throws: ExportError.archiveTooManyEntries(count: 65536)) { try ZipWriter.write(tooMany) }
    let limit = (0..<65535).map { ZipEntry(name: "f\($0)", data: Data()) }
    #expect(try ZipReading.entries(ZipWriter.write(limit)).count == 65535)
  }

  @Test func shouldRefuseAnEntryOrArchiveBeyondTheSizeLimit() {
    let limits = ZipLimits(entries: 10, bytes: 100)
    #expect(throws: ExportError.archiveEntryTooLarge(name: "big", bytes: 101)) { try ZipWriter.write([ZipEntry(name: "big", data: Data(count: 101))], limits: limits) }
    #expect(throws: ExportError.archiveTooLarge(bytes: 120)) {
      try ZipWriter.write([ZipEntry(name: "a", data: Data(count: 20)), ZipEntry(name: "b", data: Data(count: 20))], limits: limits)
    }
  }

  @Test func shouldKeepTheStandardLimitsBelowZip64() {
    #expect(ZipLimits.standard.entries == 65535)
    #expect(ZipLimits.standard.bytes == 0xFFFF_FFFE)
  }

  @Test func shouldRefuseEmptyOversizedAndDuplicateNames() {
    #expect(throws: ExportError.archiveNameInvalid("")) { try ZipWriter.write([ZipEntry(name: "", data: Data())]) }
    let long = String(repeating: "a", count: 65536)
    #expect(throws: ExportError.archiveNameInvalid(long)) { try ZipWriter.write([ZipEntry(name: long, data: Data())]) }
    #expect(throws: ExportError.archiveDuplicateName("a.md")) { try ZipWriter.write([ZipEntry(name: "a.md", data: Data()), ZipEntry(name: "a.md", data: Data())]) }
  }

  @Test func shouldBeAcceptedByTheSystemUnzipWhenItIsInstalled() throws {
    let unzip = "/usr/bin/unzip"
    try #require(FileManager.default.isExecutableFile(atPath: unzip), "unzip is not installed")
    let entries = [entry("chapters/0001.md", String(repeating: "Tide. ", count: 5000)), entry("日本語 ünï.md", "Text"), entry("manifest.json", "{\n  \"a\": 1\n}")]
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent("stored-zip-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: directory) }
    let archive = directory.appendingPathComponent("test.shadownovel")
    try ZipWriter.write(entries).write(to: archive)

    let test = try run(unzip, ["-t", archive.path])
    #expect(test.status == 0)
    #expect(test.output.contains("No errors detected"))

    // Apple's unzip mangles UTF-8 names on extraction, so only the ASCII entries are extracted; -t above still checks them all.
    let plain = entries.filter { $0.name.utf8.allSatisfy { $0 < 0x80 } }
    let plainArchive = directory.appendingPathComponent("plain.shadownovel")
    try ZipWriter.write(plain).write(to: plainArchive)
    let extracted = directory.appendingPathComponent("out")
    #expect(try run(unzip, ["-q", plainArchive.path, "-d", extracted.path]).status == 0)
    for item in plain {
      #expect(try Data(contentsOf: extracted.appendingPathComponent(item.name)) == item.data)
    }
  }

  private static func methods(_ archive: Data) throws -> [UInt16] {
    let bytes = [UInt8](archive)
    let end = bytes.count - 22
    var cursor = Int(bytes[end + 16]) | Int(bytes[end + 17]) << 8 | Int(bytes[end + 18]) << 16 | Int(bytes[end + 19]) << 24
    var methods = [UInt16]()
    for _ in 0..<(Int(bytes[end + 10]) | Int(bytes[end + 11]) << 8) {
      methods.append(UInt16(bytes[cursor + 10]) | UInt16(bytes[cursor + 11]) << 8)
      cursor += 46 + (Int(bytes[cursor + 28]) | Int(bytes[cursor + 29]) << 8)
    }
    return methods
  }

  private func run(_ tool: String, _ arguments: [String]) throws -> (status: Int32, output: String) {
    let process = Process()
    process.executableURL = URL(fileURLWithPath: tool)
    process.arguments = arguments
    let pipe = Pipe()
    process.standardOutput = pipe
    process.standardError = pipe
    try process.run()
    let output = pipe.fileHandleForReading.readDataToEndOfFile()
    process.waitUntilExit()
    return (process.terminationStatus, String(decoding: output, as: UTF8.self))
  }
}
