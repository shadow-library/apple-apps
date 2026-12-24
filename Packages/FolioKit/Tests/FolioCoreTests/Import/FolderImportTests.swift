import Foundation
import Testing

@testable import FolioCore

@Suite("Import folders", TestTimeLimit.standard)
struct FolderImportTests {
  private static let outline = ["Attachments", "/Projects", "  Boat", "    Sails", "  House", "    Roof", "Welcome aboard"]

  @Test func shouldKeepAFolderOfNotes() async throws {
    let desk = try ImportDesk()
    let found = try await desk.bring(ImportDesk.fixture("vault"))
    #expect(found.plan.origin == .files)
    #expect(found.plan.suggestedTitle == "vault")
    #expect(found.outline == Self.outline)
    let welcome = try found.page("Welcome aboard")
    #expect(welcome.page.icon == .emoji("🧭"))
    #expect(found.tags[welcome.page.id] == ["start", "two words"])
    #expect(welcome.page.createdAt == 1_767_341_700_000)
    #expect(welcome.page.editedAt == 1_770_076_800_000)
    #expect(
      found.lines(welcome) == [
        // What the front matter says beyond what a page has a place for.
        "table", "  table_row aliases Hello", "  table_row mood calm",
        "paragraph See [Boat|Boat], [the sails|Sails] and [Sails#Storm jib|Sails#Storm jib].\nA line right below. #not a tag", "image <chart.png>", "paragraph ![[missing.png]]",
        "paragraph [[Nowhere]] and [mail|mailto:harbour@example.com].",
      ])
    #expect(found.lines(try found.page("House")) == ["paragraph The note inside its own folder."])
    #expect(found.lines(try found.page("Attachments")) == ["file <unused.pdf>"])
    #expect(found.warnings == ["attachment_missing Welcome.md | missing.png", "hidden_file .obsidian", "link_target_missing Welcome.md | Nowhere"])
  }

  @Test func shouldReadTheSameFromAnArchive() async throws {
    let desk = try ImportDesk()
    let files = try ImportDesk.files(of: "vault")
    let whole = try await desk.bring(try desk.zip(files, as: "vault.zip"))
    #expect(whole.outline == Self.outline)
    // A folder around everything is only the name of the whole.
    let wrapped = try await desk.bring(try desk.zip(Dictionary(uniqueKeysWithValues: files.map { ("My notes/" + $0.key, $0.value) }), as: "Archive.zip"))
    #expect(wrapped.outline == Self.outline)
    #expect(wrapped.plan.suggestedTitle == "My notes")
  }

  @Test func shouldKeepASmallWebsite() async throws {
    let desk = try ImportDesk()
    let found = try await desk.bring(ImportDesk.fixture("website"))
    #expect(found.outline == ["/pages", "  About us", "Sea and shore"])
    let index = found.lines(try found.page("Sea and shore"))
    #expect(index.prefix(2) == ["paragraph Read [about us|About us#Who we are] or nothing.", "image <shell.png>"])
    #expect(found.lines(try found.page("About us")) == ["heading_2 Who we are", "paragraph Three people and a boat. [Back|Sea and shore]"])
    #expect(found.warnings == ["link_target_missing index.html | pages/none.html", "skipped_file style.css", "unsupported_block index.html | input"])
  }

  @Test func shouldKeepEmptyFoldersAndLeaveHiddenFilesOut() async throws {
    let desk = try ImportDesk()
    let root = try desk.place(["Notes/One.md": "one", ".secret/Two.md": "two", "Notes/.Three.md": "three", ".DS_Store": "", "Notes/._One.md": "x"], in: "Mine")
    try FileManager.default.createDirectory(at: root.appending(path: "Later/Much later"), withIntermediateDirectories: true)
    let found = try await desk.bring(root)
    #expect(found.outline == ["/Later", "  /Much later", "/Notes", "  One"])
    #expect(found.warnings == ["hidden_file .secret", "hidden_file Notes/.Three.md"])
  }

  /// A text or a table leads to pages and to the web, not to files, so a file it names follows it.
  @Test func shouldPutALinkedFileAfterItsText() async throws {
    let desk = try ImportDesk()
    let found = try await desk.bring(
      try desk.place(
        [
          "A.md":
            "The [plan](files/plan.pdf) and [again](files/plan.pdf), or [this](files/gone.pdf).\n\n[plan](files/plan.pdf)\n\n| a |\n|---|\n| 7 [list](files/list.xlsx) |\n\nEnd.",
          "files/plan.pdf": "%PDF-1.4", "files/list.xlsx": "x",
        ], in: "Docs"))
    #expect(
      found.lines(try found.page("A")) == [
        "paragraph The plan and again, or this.", "file <plan.pdf>", "file <plan.pdf>", "file <plan.pdf>", "table", "  table_row a", "  table_row 7 list", "file <list.xlsx>",
        "paragraph End.",
      ])
    #expect(found.outline == ["A"])
    #expect(found.warnings == ["attachment_missing A.md | files/gone.pdf"])
  }

  @Test func shouldFindPagesByEveryWayNotesNameThem() async throws {
    let desk = try ImportDesk()
    let found = try await desk.bring(
      try desk.place(
        [
          "Start.md":
            "[[Übung]] [[deep/Übung]] [[Start#Über uns]] [x](deep/%C3%9Cbung.md) [y](DEEP/übung.md) [z](deep/%C3%9Cbung.md#zwei-teile) [[#Über uns]] [n](#nirgends)\n\n## Über uns",
          "Übung.md": "top", "deep/U\u{308}bung.md": "# Übung zwei\n\n## Zwei Teile\n\nend",
        ], in: "Notizen"))
    let text = try #require(found.lines(try found.page("Start")).first)
    #expect(
      text == "paragraph [Übung|Übung] [deep/Übung|Übung zwei] [Start#Über uns|Start#Über uns] [x|Übung zwei] [y|Übung zwei] [z|Übung zwei#Zwei Teile] [Über uns|Start#Über uns] n"
        || text
          == "paragraph [Übung|Übung] [deep/Übung|Übung zwei] [Start#Über uns|Start#Über uns] [x|Übung zwei] [y|Übung zwei] [z|Übung zwei#Zwei Teile] [#Über uns|Start#Über uns] [n|Start]",
      "\(text)")
  }

  @Test func shouldTellFrontMatterItCannotRead() async throws {
    let desk = try ImportDesk()
    let long = String(repeating: "t", count: 101)
    let found = try await desk.bring(
      try desk.place(["A.md": "---\ndate: 2026-02-30\ntags: \(long), sea\ncover: https://pictures.example/a.png\n---\nText"], in: "N"))
    let page = try found.page("A")
    #expect(found.tags[page.page.id] == ["sea"])
    #expect(found.warnings.contains("tag_left_out A.md | \(long)"))
    #expect(found.lines(page).contains { $0.contains("date 2026-02-30") })
    #expect(found.lines(page).contains { $0.contains("https://pictures.example/a.png") })
  }

  /// A picture that is not there is told whatever its address looks like, and a link into another disk is no link any more.
  @Test func shouldTellAddressesNothingCanOpen() async throws {
    let desk = try ImportDesk()
    let text = "![a](cid:1234) ![b](data:image/png;base64,AAAA) [c](C:\\Notes\\plan.md) [d](mailto:me@example.com) [e](obsidian://open?vault=x)"
    let found = try await desk.bring(try desk.place(["A.md": text], in: "Odd"))
    #expect(found.warnings(.attachmentMissing).map(\.detail) == ["cid:1234", "data:image/png;base64,AAAA"])
    #expect(found.warnings(.linkTargetMissing).map(\.detail) == ["C:\\Notes\\plan.md"])
    let line = try #require(found.lines(try found.page("A")).first)
    #expect(line.contains("[d|mailto:me@example.com]"))
    #expect(line.contains("[e|obsidian://open?vault=x]"))
    #expect(!line.contains("C:"))
  }

  @Test func shouldFindTheNearestOfOneName() async throws {
    let desk = try ImportDesk()
    let found = try await desk.bring(
      try desk.place(
        ["Start.md": "[[b/Same]] [[Same]] [[x/b/Same]] [[y/Same]]", "a/Same.md": "1", "a/b/Same.md": "2", "x/b/Same.md": "3", "x/b/Way.md": "[[Same]] [[b/Same]]"], in: "Notes"))
    func leads(_ title: String) throws -> [String] {
      try found.page(title).blocks.branches.flatMap {
        $0.block.text.targets.map { target in target.page.flatMap { found.bundle.pages[$0]?.blocks.branches.first?.block.text.plain } ?? "?" }
      }
    }
    #expect(try leads("Start") == ["2", "1", "3"])
    #expect(try leads("Way") == ["3", "3"])
    #expect(found.warnings(.linkTargetMissing).map(\.detail) == ["y/Same"])
  }
}
