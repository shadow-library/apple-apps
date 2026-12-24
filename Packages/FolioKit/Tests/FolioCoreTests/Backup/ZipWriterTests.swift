import Foundation
import ShadowCore
import ShadowTestSupport
import Testing

@testable import FolioCore

@Suite("ZipWriter", TestTimeLimit.standard)
struct ZipWriterTests {
  private static let entries: [(name: String, content: Data)] = [
    ("empty.txt", Data()),
    ("notes/Café – 日本語 👩‍👩‍👧.md", Data(String(repeating: "A line of words.\n", count: 500).utf8)),
    ("notes/short.md", Data("ab".utf8)),
    ("files/picture.png", Data((0..<200_000).map { UInt8(truncatingIfNeeded: $0 &* 31 ^ $0 >> 7) })),
  ]

  private func sample(_ folder: ArchiveFolder, _ name: String = "sample.zip", modified: ZipTime = .none) throws -> URL {
    try folder.write(name) { writer in for entry in Self.entries { try writer.add(entry.content, as: entry.name, modified: modified) } }
  }

  @Test func shouldReadBackEveryEntry() throws {
    let folder = try ArchiveFolder()
    let zip = try ZipArchive(contentsOf: try sample(folder), maximumBytes: .max, maximumEntries: .max)
    #expect(Set(zip.entries.keys) == Set(Self.entries.map(\.name)))
    for (name, content) in Self.entries {
      let entry = try #require(zip.entries[name])
      #expect(try zip.contents(of: entry, maximumBytes: .max) == content)
      #expect(entry.isDeflated == name.contains("Café"), "Only a text that shrinks is deflated: \(name)")
    }
  }

  @Test func shouldWriteEqualBytesForEqualInputAndSayTheirCount() throws {
    let folder = try ArchiveFolder()
    let first = try Data(contentsOf: sample(folder, "first.zip"))
    #expect(try Data(contentsOf: sample(folder, "second.zip")) == first)
    var writer = try ZipWriter(creating: folder.file("third.zip"))
    for entry in Self.entries { try writer.add(entry.content, as: entry.name) }
    #expect(try writer.finish() == first.count)
  }

  @Test func shouldAddAFileFromTheDiskAsItWouldItsBytes() throws {
    let folder = try ArchiveFolder()
    let content = Self.entries[3].content
    let source = folder.file("source")
    try content.write(to: source)
    let mapped = try folder.write("mapped.zip") { try $0.add(contentsOf: source, as: "a.png") }
    let direct = try folder.write("direct.zip") { try $0.add(content, as: "a.png") }
    #expect(try Data(contentsOf: mapped) == Data(contentsOf: direct))
  }

  @Test func shouldRefuseNamesThatLeaveTheFolderOrAreTaken() throws {
    let folder = try ArchiveFolder()
    var writer = try ZipWriter(creating: folder.file("a.zip"))
    try writer.add(Data(), as: "a")
    for name in ["", "/a", "../a", "a/../b", "a//b", "./a", "a\\b", "C:/a", "a\u{0}b", "a", String(repeating: "n", count: ZipWriter.maximumNameBytes + 1)] {
      let error = #expect(throws: FolioError.self) { try writer.add(Data(), as: name) }
      #expect(error?.reason == .archiveName, "\(name.prefix(20))")
    }
  }

  @Test func shouldRefuseMoreThanTheFormatHolds() throws {
    let folder = try ArchiveFolder()
    var few = try ZipWriter(creating: folder.file("few.zip"), limits: ZipLimits(entries: 2, bytes: .max))
    try few.add(Data(), as: "1")
    try few.add(Data(), as: "2")
    #expect(throws: FolioError.self) { try few.add(Data(), as: "3") }
    var small = try ZipWriter(creating: folder.file("small.zip"), limits: ZipLimits(entries: 10, bytes: 1000))
    try small.add(Data(count: 700), as: "1")
    let error = #expect(throws: FolioError.self) { try small.add(Data(count: 200), as: "2") }
    #expect(error?.reason == .backupTooLarge)
  }

  @Test func shouldFillTheLimitExactly() throws {
    let folder = try ArchiveFolder()
    let bytes = 30 + 46 + 2 + 22 + 100
    var exact = try ZipWriter(creating: folder.file("exact.zip"), limits: ZipLimits(entries: 1, bytes: bytes))
    try exact.add(Data(count: 100), as: "a")
    #expect(try exact.finish() == bytes)
    #expect(AttachmentFinder.size(folder.file("exact.zip")) == bytes)
  }

  @Test func shouldReadBackAnArchiveWithAsManyEntriesAsItMayHave() throws {
    let folder = try ArchiveFolder()
    let url = try folder.write("many.zip") { writer in for index in 0..<ZipLimits.standard.entries { try writer.add(Data(), as: "\(index)") } }
    #expect(try ZipArchive(contentsOf: url, maximumBytes: .max, maximumEntries: .max).entries.count == ZipLimits.standard.entries)
  }

  #if os(Linux) || os(macOS)
    @Test(.enabled(if: Tool.unzip != nil)) func shouldPassTheSystemsUnzip() throws {
      let folder = try ArchiveFolder()
      let output = try Tool.run(try #require(Tool.unzip), ["-t", try sample(folder).path(percentEncoded: false)])
      #expect(output.contains("No errors detected"), "\(output)")
    }

    @Test(.enabled(if: Tool.python != nil)) func shouldBeReadByAnotherZipReader() throws {
      let folder = try ArchiveFolder()
      let day = try #require(CivilDate(year: 2026, month: 3, day: 9))
      let time = ZipTime(day.date(minute: 9 * 60 + 41, in: .gmt).addingTimeInterval(32), in: .gmt)
      let script = """
        import sys, zipfile
        z = zipfile.ZipFile(sys.argv[1])
        assert z.testzip() is None
        for i in z.infolist(): print(i.filename, i.file_size, i.date_time)
        """
      let output = try Tool.run(try #require(Tool.python), ["-I", "-X", "utf8", "-c", script, try sample(folder, modified: time).path(percentEncoded: false)])
      let expected = Self.entries.map { "\($0.name) \($0.content.count) (2026, 3, 9, 9, 41, 32)" }
      #expect(output.split(separator: "\n").map(String.init) == expected)
    }
  #endif

  @Test func shouldKeepTheTimeAZipCanName() throws {
    #expect(ZipTime(.distantPast, in: .gmt) == .none)
    #expect(ZipTime(.distantFuture, in: .gmt) == .none)
    let last = try #require(CivilDate(year: 2107, month: 12, day: 31))
    let time = ZipTime(last.date(minute: 24 * 60 - 1, in: .gmt).addingTimeInterval(59), in: .gmt)
    #expect(time.date == 127 << 9 | 12 << 5 | 31)
    #expect(time.time == 23 << 11 | 59 << 5 | 29)
  }
}

#if os(Linux) || os(macOS)
  enum Tool {
    static let unzip = find("unzip")
    /// On a Mac without the developer tools, asking for Python offers to install them.
    static let python: URL? = {
      #if os(Linux)
        find("python3")
      #else
        nil
      #endif
    }()

    private static func find(_ name: String) -> URL? {
      ["/usr/bin", "/usr/local/bin"].map { URL(filePath: "\($0)/\(name)") }.first { FileManager.default.isExecutableFile(atPath: $0.path(percentEncoded: false)) }
    }

    static func run(_ tool: URL, _ arguments: [String]) throws -> String {
      let process = Process()
      let pipe = Pipe()
      process.executableURL = tool
      process.arguments = arguments
      process.standardOutput = pipe
      process.standardError = pipe
      try process.run()
      let output = pipe.fileHandleForReading.readDataToEndOfFile()
      process.waitUntilExit()
      return String(decoding: output, as: UTF8.self)
    }
  }
#endif
