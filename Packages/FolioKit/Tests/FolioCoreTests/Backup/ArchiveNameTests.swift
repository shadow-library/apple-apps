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
  ])
  func shouldMakeANameAnySystemTakes(_ title: String, _ name: String) {
    #expect(ArchiveName.file(title) == name)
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
    let odd: [Character] = ["/", "\\", ".", " ", ":", "\u{0}", "\u{202E}", "\n", "|", "?", "~", "é", "語", "👩‍👩‍👧", "\u{200D}", "\u{301}"]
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
