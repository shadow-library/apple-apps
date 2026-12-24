import Foundation
import Testing

@testable import FolioCore

@Suite("Import single files", TestTimeLimit.standard)
struct LooseImportTests {
  private static let png = Data([
    0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 0, 0, 0, 13, 0x49, 0x48, 0x44, 0x52, 0, 0, 0, 9, 0, 0, 0, 5, 8, 2, 0, 0, 0,
  ])

  @Test func shouldMakeAPageOfEachText() async throws {
    let desk = try ImportDesk()
    let root = try desk.place(
      ["Letter.txt": "Dear all,\n\n# no heading here\nyours", "Note.md": "# A note\n\nText.", "Web.html": "<p>Hello</p>", "README": "plain words"], in: "Loose")
    let urls = ["Letter.txt", "Note.md", "Web.html", "README"].map { root.appending(path: $0) }
    let plan = try await desk.importer.plan(urls)
    #expect(plan.suggestedTitle == nil)
    let found = try await desk.content(of: try await desk.importer.apply(plan), plan)
    #expect(found.outline == ["A note", "Letter", "README", "Web"])
    #expect(found.lines(try found.page("Letter")) == ["paragraph Dear all,", "paragraph # no heading here", "paragraph yours"])
    #expect(found.lines(try found.page("README")) == ["paragraph plain words"])
  }

  @Test func shouldPutPicturesOnOnePage() async throws {
    let desk = try ImportDesk()
    let root = try desk.place(["Beach.png": Self.png, "Boat.jpg": Self.png, "Scan": Self.png], in: "Pictures")
    let all = try await desk.bring(root.appending(path: "Beach.png"), root.appending(path: "Boat.jpg"), root.appending(path: "Scan"))
    #expect(all.outline == ["Pictures"])
    #expect(all.lines(try all.page("Pictures")) == ["image <Beach.png>", "image <Boat.jpg>", "image <Scan>"])
    // The name said something else than the file is.
    #expect(try all.page("Pictures").blocks.branches.map(\.block.attributes.file?.type) == ["public.png", "public.png", "public.png"])
    let one = try await desk.bring(root.appending(path: "Beach.png"))
    #expect(one.outline == ["Beach"])
    let file = try #require(try one.page("Beach").blocks.branches.first?.block.attributes.file)
    #expect((file.width, file.height, file.bytes) == (9, 5, Self.png.count))
  }

  @Test func shouldKeepFilesOfOneNameApart() async throws {
    let desk = try ImportDesk()
    let root = try desk.place(["a/Plan.md": "first", "b/Plan.md": "second", "b/Plan.pdf": "%PDF-1.4"], in: "Both")
    let found = try await desk.bring(root.appending(path: "a/Plan.md"), root.appending(path: "b/Plan.md"), root.appending(path: "b/Plan.pdf"))
    #expect(found.outline == ["Plan", "Plan", "Plan 2"])
    #expect(found.lines(try found.page("Plan 2")) == ["paragraph second"])
  }

  @Test func shouldKeepSeveralFoldersApart() async throws {
    let desk = try ImportDesk()
    let found = try await desk.bring(try desk.place(["A.md": "a"], in: "One"), try desk.place(["B.md": "b", "C.md": "c"], in: "Two"), desk.folder.url.appending(path: "One/A.md"))
    #expect(found.outline == ["/One", "  A", "/Two", "  B", "  C", "A"])
    #expect(found.plan.suggestedTitle == nil)
  }

  @Test func shouldReadTextsInOtherEncodings() async throws {
    let desk = try ImportDesk()
    let latin = Data("Stra".utf8) + [0xDF] + Data("e nach K".utf8) + [0xF6] + Data("ln".utf8)
    let wide = Data([0xFF, 0xFE]) + (try #require("Größe".data(using: .utf16LittleEndian)))
    let found = try await desk.bring(try desk.place(["latin.txt": latin, "wide.md": wide], in: "Old"))
    #expect(found.lines(try found.page("latin")) == ["paragraph Straße nach Köln"])
    #expect(found.lines(try found.page("wide")) == ["paragraph Größe"])
  }

  @Test func shouldKeepPicturesWrittenIntoAText() async throws {
    let desk = try ImportDesk()
    let address = "data:image/png;base64,\(Self.png.base64EncodedString())"
    let found = try await desk.bring(try desk.place(["A.html": "<p>See</p><img src=\"\(address)\"><img src=\"\(address)\"><img src=\"data:image/png;base64,!!\">"], in: "Web"))
    let page = try found.page("A")
    #expect(found.lines(page).filter { $0.hasPrefix("image") } == ["image <Picture 1.png>", "image <Picture 1.png>"])
    #expect(try await found.content(of: page.blocks.branches[1].block.attributes.file) == Self.png)
    #expect(found.warnings(.attachmentMissing).count == 1)
  }

  @Test func shouldTellTheAppsOwnFilesFromOthers() async throws {
    let desk = try ImportDesk()
    let (backup, pages) = (Fixture.url("backup/v1.foliobackup"), Fixture.url("backup/v1.foliopages"))
    #expect(await ImportSource.detect([backup]) == .backup(backup))
    #expect(await ImportSource.detect([pages]) == .pages(pages))
    let renamed = try desk.place(["Backup.zip": try Data(contentsOf: backup)], in: "Renamed").appending(path: "Backup.zip")
    #expect(await ImportSource.detect([renamed]) == .backup(renamed))
    let other = try desk.zip(["A.md": "a"], as: "Notes.zip")
    #expect(await ImportSource.detect([other]) == .files([other]))
    #expect(await ImportSource.detect([backup, other]) == .files([backup, other]))
    #expect(await desk.desk.refusal { _ = try await desk.importer.plan([renamed]) } == .importNative)
  }
}
