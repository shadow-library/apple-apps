import Foundation
import Testing

@testable import FolioCore

@Suite("Import parts", TestTimeLimit.quick)
struct ImportPartsTests {
  private static func webP(_ kind: String, _ rest: [UInt8]) -> Data { Data("RIFF\0\0\0\0WEBPVP8\(kind)".utf8) + Data([0, 0, 0, 0] + rest) + Data(count: 8) }

  /// A picture with a preview's worth of other parts before its size, turned as a phone held upright does.
  private static func jpeg(orientation: UInt8?) -> Data {
    let exif =
      orientation.map { Data([0xFF, 0xE1, 0, 34]) + Data("Exif\0\0MM\0*\0\0\0\u{8}\0\u{1}\u{1}\u{12}\0\u{3}\0\0\0\u{1}\0".utf8) + Data([$0, 0, 0, 0, 0, 0, 0]) } ?? Data()
    return Data([0xFF, 0xD8]) + exif + Data([0xFF, 0xDB, 0, 4, 1, 2, 0xFF, 0xC2, 0, 11, 8, 0x01, 0x02, 0x03, 0x04, 1, 1, 0x11, 0]) + Data(count: 12)
  }

  @Test func shouldReadTheSizeOfAPicture() throws {
    func expect(_ content: Data, _ width: Int?, _ height: Int?, _ location: SourceLocation = #_sourceLocation) {
      let size = PictureSize.read(content)
      #expect(size?.width == width && size?.height == height, "\(String(describing: size))", sourceLocation: location)
    }
    expect(Data([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 0, 0, 0, 13]) + Data("IHDR".utf8) + Data([0, 1, 0, 2, 0, 0, 1, 0]), 65_538, 256)
    expect(Data("GIF89a".utf8) + Data([0x40, 0x01, 0xF0, 0x00]), 320, 240)
    expect(Self.jpeg(orientation: nil), 0x0304, 0x0102)
    expect(Self.jpeg(orientation: 1), 0x0304, 0x0102)
    expect(Self.jpeg(orientation: 6), 0x0102, 0x0304)
    expect(Self.webP("X", [0, 0, 0, 0, 0x7F, 0x02, 0, 0xDF, 0x01, 0]), 640, 480)
    expect(Self.webP(" ", [0, 0, 0, 0x9D, 0x01, 0x2A, 0x80, 0x02, 0xE0, 0x01]), 640, 480)
    expect(Self.webP("L", [0x2F, 0x7F, 0xC2, 0x77, 0x00]), 640, 480)
    // Cut short, or without a size.
    for length in 0..<40 { _ = PictureSize.read(Self.jpeg(orientation: 6).prefix(length)) }
    expect(Data("GIF89a".utf8) + Data([0, 0, 0, 0]), nil, nil)
    expect(Data("%PDF-1.4".utf8), nil, nil)
  }

  @Test(arguments: [
    ("a/b.md", "", "a/b.md"), ("b.md", "a", "a/b.md"), ("../b.md", "a", "b.md"), ("../../b.md", "a", nil), ("./x/../b.md", "a/c", "a/c/b.md"), ("/b.md", "a/c", "b.md"),
    ("..", "", nil),
    ("a//b", "", "a/b"),
  ]) func shouldFollowPathsButNeverOut(_ path: String, _ folder: String, _ wanted: String?) { #expect(ImportPath.resolved(path, from: folder) == wanted) }

  @Test func shouldTellFilesByNameAndContent() {
    #expect(FileKind(name: "Notes v1.2") == nil)
    #expect(FileKind(name: ".profile") == nil)
    #expect(FileKind(name: "a.MARKDOWN") == .markdown)
    #expect(FileKind(name: "folio.json") == .sidecar)
    #expect(FileKind(name: "other.json") == .attachment(type: "public.json"))
    #expect(FileKind(name: "x.unheard") == .attachment(type: FileType.data))
    #expect(FileKind(content: Data("\u{FEFF} <!DOCTYPE html><p>".utf8)) == .html)
    #expect(FileKind(content: Data("words".utf8)) == .text)
    #expect(FileKind(content: Data()) == .attachment(type: FileType.data))
    #expect(FileKind(content: Data([1, 0, 2])) == .attachment(type: FileType.data))
    #expect(ImportPath.precedes("Note 2", "note 10"))
  }

  @Test func shouldFindHeadingsByTheirAddress() {
    func heading(_ text: RichText, _ children: [BlockBranch] = []) -> BlockBranch { BlockBranch(Block(.heading2, text), children) }
    let branches = [
      heading("Plan"), heading("What's new?", [heading("Éclair & Tea")]), heading("Plan"), heading("Plan-1"), BlockBranch(Block(.paragraph, "No heading")), heading("日本 語"),
    ]
    let names = HeadingNames(title: "Plan", branches)
    func id(_ index: Int) -> BlockID { branches[index].block.id }
    // The title itself has the first name.
    #expect(names["plan-1"] == id(0))
    #expect(names["plan-2"] == id(2))
    #expect(names["plan-1-1"] == id(3))
    #expect(names["whats-new"] == id(1))
    #expect(names["Whats-New"] == id(1))
    #expect(names["What's new?"] == id(1))
    #expect(names["éclair--tea"] == branches[1].children[0].block.id)
    #expect(names["What's new?#éclair & tea"] == branches[1].children[0].block.id)
    #expect(names["日本-語"] == id(5))
    #expect(names["no-heading"] == nil)
  }

  @Test func shouldTellEachWarningOnce() {
    var notes = ImportNotes()
    notes.add(.linkTargetMissing, "A.md", "b.md")
    notes.add(.hiddenFile, ".git")
    notes.add(.linkTargetMissing, "A.md", "b.md", count: 2)
    var more = ImportNotes()
    more.add(.hiddenFile, ".git")
    notes.add(more)
    #expect(notes.warnings == [ImportWarning(.linkTargetMissing, "A.md", "b.md", count: 3), ImportWarning(.hiddenFile, ".git", count: 2)])
    #expect(Set(ImportWarning.Kind.allCases.map(\.rawValue)).count == ImportWarning.Kind.allCases.count)
  }

  @Test func shouldTellPicturesTooLargeForTheirText() {
    let large = String(repeating: "A", count: MarkupLimits.embeddedPicture)
    let text = "![a](data:image/png;base64,\(large)) and ![b](data:image/gif;base64,AAAA)"
    #expect(PageFileReader.oversizedPictures(in: text) == ["data:image/png;base64,AAAAAAAAAAAAAAAAAA"])
    #expect(PageFileReader.oversizedPictures(in: "![b](data:image/gif;base64,AAAA)").isEmpty)
  }
}
