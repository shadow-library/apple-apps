import Foundation
import ShadowTestSupport
import Testing

@testable import FolioCore

@Suite("ArchiveName", TestTimeLimit.standard)
struct ArchiveNameTests {
  @Test(arguments: [
    ("Plan", "Plan"), ("", "Untitled"), ("   ", "Untitled"), ("...", "Untitled"), ("a/b\\c:d|e", "a-b-c-d-e"), (".hidden", "hidden"), ("Ends with dots. . .", "Ends with dots"),
    ("line\nbreak\u{2028}and\ttab", "line break and tab"), ("what? \"why\" <now>*", "what why now"), ("../../etc/passwd", "-..-etc-passwd"), ("CON", "_CON"),
    ("nul.txt", "_nul.txt"), ("Desktop.ini", "_Desktop.ini"), ("desktop", "desktop"), ("__MACOSX", "___MACOSX"),
    ("com1 .x", "_com1 .x"), ("Console", "Console"), ("a\u{202E}gnp.exe", "a gnp.exe"), ("👩‍👩‍👧 family", "👩‍👩‍👧 family"), ("cafe\u{301}", "caf\u{E9}"),
    ("w\u{456B1}H", "w H"), ("\u{456B1}\u{378}", "Untitled"), ("\u{E000}", "\u{E000}"),
  ])
  func shouldMakeANameAnySystemTakes(_ title: String, _ name: String) {
    #expect(ArchiveName.file(title) == name)
  }

  @Test(arguments: [
    ("Receipt  2024?.pdf", "Receipt  2024?.pdf"), ("cafe\u{301}.txt", "cafe\u{301}.txt"), ("a/b:c.png", "a-b-c.png"),
    ("", "File"), (".png", "File.png"), ("w\u{456B1}\u{0}.png", "w  .png"),
  ])
  func shouldLeaveAFileItsOwnName(_ given: String, _ name: String) {
    #expect(ArchiveName.local(given, fallback: "File").unicodeScalars.elementsEqual(name.unicodeScalars))
  }

  @Test func shouldKeepTheEndingOfANameThatIsTooLong() {
    let name = ArchiveName.local(String(repeating: "é", count: 200) + ".jpeg", fallback: "File")
    #expect(name.hasSuffix("é.jpeg"))
    #expect(name.utf8.count <= 255)
    #expect(ArchiveName.local("a" + String(repeating: "\u{301}", count: 400) + ".png", fallback: "File") == "File.png")
  }

  /// Which characters a disk takes is for the system to say, and newer ones come with every version of Unicode.
  @Test func shouldMakeNamesTheDiskTakes() throws {
    let folder = FileManager.default.temporaryDirectory.appending(path: "folio-names-\(UUID().uuidString)", directoryHint: .isDirectory)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: folder) }
    var refused = Set<String>()
    for value in stride(from: UInt32(0x20), to: 0x11_0000, by: 61) {
      guard let scalar = Unicode.Scalar(value) else { continue }
      let given = "a\(Character(scalar))b"
      for name in Set([ArchiveName.file(given), ArchiveName.local(given, fallback: "File")]) {
        let file = folder.appending(path: name, directoryHint: .notDirectory)
        guard (try? Data().write(to: file)) == nil else { continue }
        let age = scalar.properties.age.map { "\($0.major).\($0.minor)" } ?? "none"
        refused.insert("U+\(String(value, radix: 16)) of Unicode \(age)")
      }
    }
    #expect(refused.isEmpty, "\(refused.count) names refused, such as \(refused.sorted().prefix(20))")
  }

  @Test func shouldCutALongTitleBetweenCharacters() {
    let name = ArchiveName.file(String(repeating: "👩‍👩‍👧", count: 40), extension: "md")
    #expect(name.hasSuffix(".md"))
    #expect(name.utf8.count <= ArchiveName.maximumBytes)
    #expect(Set(name.dropLast(3)) == ["👩‍👩‍👧"])
    #expect(ArchiveName.file("a" + String(repeating: "\u{301}", count: 400)) == "Untitled", "One character longer than any name is not cut apart")
  }

  @Test func shouldTellNamesInOneFolderApart() {
    var names = ArchiveNames()
    #expect(names.unique("Plan", extension: "md") == "Plan.md")
    #expect(names.unique("PLAN", extension: "md") == "PLAN 2.md")
    #expect(names.unique("plan 2", extension: "md") == "plan 2 2.md")
    #expect(names.unique("Plan", extension: "md") == "Plan 3.md")
    #expect(names.unique("Plan", extension: "csv") == "Plan.csv")
    #expect(names.unique("Plan", extension: "md", in: "Folder") == "Plan.md")
    #expect(names.unique("caf\u{E9}") == "caf\u{E9}")
    #expect(names.unique("cafe\u{301}") == "caf\u{E9} 2")
  }

  @Test func shouldNameThousandsOfUntitledPages() {
    var names = ArchiveNames()
    let made = (0..<20_000).map { _ in names.unique("", extension: "md") }
    #expect(Set(made).count == made.count)
    #expect(made.last == "Untitled 20000.md")
  }

  @Test func shouldAlwaysMakeASafeNameThatStaysAsItIs() {
    var generator = SeededGenerator(seed: 41)
    var names = ArchiveNames()
    var made = Set<String>()
    let odd: [Character] = ["/", "\\", ".", " ", ":", "\u{0}", "\u{202E}", "\n", "|", "?", "~", "é", "語", "👩‍👩‍👧", "\u{200D}", "\u{301}", "\u{456B1}"]
    for _ in 0..<3_000 {
      let title = String((0..<Int.random(in: 0...60, using: &generator)).map { _ in odd.randomElement(using: &generator) ?? "a" })
      let name = names.unique(title, extension: "md")
      #expect(ArchiveName.isSafePath(name) && !name.contains("/") && !name.hasPrefix("."))
      #expect(name.utf8.count <= ArchiveName.maximumBytes)
      #expect(made.insert(name.precomposedStringWithCanonicalMapping.lowercased()).inserted)
      let plain = ArchiveName.file(title)
      #expect(ArchiveName.file(plain) == plain)
    }
  }
}
