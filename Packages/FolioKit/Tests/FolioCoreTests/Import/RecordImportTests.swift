import Foundation
import ShadowCore
import ShadowSync
import Testing

@testable import FolioCore

/// Exports of the app itself. The files are a real export, frozen in `Fixtures/import/folio`.
@Suite("Import our own export", TestTimeLimit.standard)
struct RecordImportTests {
  private static let outline = ["#Sheds", "  -North shed", "  -South shed", "Garden", "  #Beds", "    -By the wall", "    -Long bed", "    -Pots", "/Plans", "  Spring"]

  private static func files() throws -> [String: Data] { try ImportDesk.files(of: "folio") }

  /// The export with some files changed; an empty text takes one out.
  private static func files(_ changes: [String: (String) -> String]) throws -> [String: Data] {
    var files = try files()
    for (path, change) in changes {
      let text = change(files[path].map { String(decoding: $0, as: UTF8.self) } ?? "")
      files[path] = text.isEmpty ? nil : Data(text.utf8)
    }
    return files
  }

  @Test func shouldBringEverythingBack() async throws {
    let desk = try ImportDesk()
    let found = try await desk.bring(try desk.zip(try Self.files(), as: "Workspace.zip"))
    #expect(found.plan.origin == .folio)
    #expect(found.plan.warnings.isEmpty)
    #expect(found.outline == Self.outline)
    let garden = try found.page("Garden")
    #expect(garden.page.icon == .symbol("leaf", .green))
    #expect(garden.page.summary == "What grows where")
    #expect(found.tags[garden.page.id] == ["outside", "every day"])
    guard case .image(_, let offset) = garden.page.cover else { throw CocoaError(.featureUnsupported) }
    #expect(offset == 250)
    #expect(
      found.lines(garden) == [
        "paragraph Start with [the first week|Spring#First week].", "paragraph Mind the frost.", "image <Beds.png>", "database_view -> Beds",
      ])
    #expect(garden.blocks.branches[1].block.attributes.color == .blue)

    let beds = try found.page("Beds")
    #expect(
      found.columns(beds) == ["Size: number", "State: status", "Crops: multi_select", "Sown: date", "Notes: text", "Shed: relation", "Photos: files", "Double: formula"])
    let properties = try #require(beds.database?.properties)
    #expect(properties[7].config.formula == "{\(properties[0].id.text)} * 2")
    #expect(properties[5].config.relatedDatabase == (try found.page("Sheds").page.id))
    #expect(beds.database?.options.map(\.color) == [.gray, .green, .yellow, .blue])
    let views = try #require(beds.database?.views)
    #expect(views.map(\.name) == ["All", "By State"])
    #expect(views[1].layout == .board)
    #expect(views[1].grouping?.field == .property(properties[1].id))
    #expect(views[1].sorts.map(\.field) == [.property(properties[0].id)])
    #expect(garden.blocks.branches[3].block.attributes.view == views[1].id)
    let wall = try found.page("By the wall")
    #expect(
      try found.cells(wall) == [
        "Size": "4.5", "State": "Growing", "Crops": "Kale|Peas", "Sown": "2026-03-02", "Notes": "Water often", "Shed": "North shed", "Photos": "Beds.png",
      ])
    guard case .text(let notes) = wall.cells[properties[4].id] else { throw CocoaError(.featureUnsupported) }
    #expect(notes.spans.map(\.style.marks) == [[], .bold])
    #expect(try found.cells(try found.page("Long bed"))["Shed"] == "North shed|South shed")
  }

  /// Nothing keeps an id, so an export can come back beside what it was made of, and more than once.
  @Test func shouldGiveEverythingNewIDs() async throws {
    // The export was made with the seed 1.
    let desk = try ImportDesk(seed: 2)
    let archive = try desk.zip(try Self.files(), as: "Workspace.zip")
    let first = try await desk.bring(archive)
    let second = try await desk.bring(archive)
    #expect(second.outline == Self.outline)
    #expect(Set(first.bundle.pages.keys).isDisjoint(with: second.bundle.pages.keys))
    let record = try #require(try Self.files()["folio.json"])
    let old = try #require(ExportSidecar(record))
    #expect(Set(first.bundle.pages.keys).isDisjoint(with: old.items.map(\.page.id)))
    // The tags are the same ones, though.
    #expect(Set(second.bundle.tags.keys) == Set(first.bundle.tags.keys))
    #expect(first.bundle.tags.count == 2)
  }

  /// The fixture's record has no texts, as one written before there were any, so the file is all there is to go by.
  @Test func shouldTakeTheWordsOfAFileThatWasChanged() async throws {
    let desk = try ImportDesk()
    let found = try await desk.bring(
      try desk.zip(
        try Self.files([
          "Garden.md": {
            $0.replacing("title: Garden", with: "title: Back garden").replacing("Mind the frost.", with: "Mind the *late* frost.").replacing("  - outside\n", with: "")
          },
          "Garden/Beds/By the wall.md": { $0.replacing("Size: 4.5", with: "Size: 6").replacing("Sunny until noon.", with: "Sunny all day.") },
          "Garden/New page.md": { _ in "# New page\n\nBack to [the garden](../Garden.md)." },
        ]), as: "Workspace.zip"))
    #expect(found.plan.warnings.isEmpty)
    #expect(
      found.outline == ["#Sheds", "  -North shed", "  -South shed", "Back garden", "  #Beds", "    -By the wall", "    -Long bed", "    -Pots", "  New page", "/Plans", "  Spring"])
    let garden = try found.page("Back garden")
    // The color stood in the record alone, which speaks of other words.
    #expect(
      found.lines(garden) == [
        "paragraph Start with [Spring|Spring#First week].", "paragraph Mind the late frost.", "image <Beds.png>", "database_view -> Beds",
      ])
    // As did the view; the first one with the columns of the table that stands in the file is shown.
    #expect(garden.blocks.branches[3].block.attributes.view == (try found.page("Beds").database?.views.first?.id))
    #expect(found.tags[garden.page.id] == ["every day"])
    #expect(garden.page.icon == .symbol("leaf", .green))
    let wall = try found.page("By the wall")
    #expect(found.lines(wall) == ["paragraph Sunny all day."])
    // What was not changed is still exact.
    #expect(
      try found.cells(wall) == [
        "Size": "6", "State": "Growing", "Crops": "Kale|Peas", "Sown": "2026-03-02", "Notes": "Water often", "Shed": "North shed", "Photos": "Beds.png",
      ])
    #expect(found.lines(try found.page("New page")) == ["paragraph Back to [the garden|Back garden]."])
  }

  @Test func shouldTakeWhatATableSaysNow() async throws {
    let desk = try ImportDesk()
    let found = try await desk.bring(
      try desk.zip(
        try Self.files([
          "Garden/Beds.csv": { text in
            text.replacing("Name,Size", with: "Name,Area").replacing(",Double", with: ",Double,Depth")
              // A changed name, number, option and relation; a line less and one more.
              .replacing("By the wall,4.5,Growing,\"Kale, Peas\"", with: "By the wall,5,Resting,\"Peas, Leeks\"").replacing(
                "Attachments/Beds.png,", with: "Attachments/Beds.png,9,30"
              )
              .replacing("\"North shed, South shed\",,", with: "\"South shed, Old barn\",,,20").replacing("Pots,1,Empty,,,,,,", with: "Herbs,2,Empty,,,,South shed,,,10")
          }
        ]), as: "Workspace.zip"))
    #expect(found.outline.filter { $0.hasPrefix("    -") } == ["    -By the wall", "    -Long bed", "    -Herbs"])
    #expect(
      found.columns(try found.page("Beds")) == [
        "Area: number", "State: status", "Crops: multi_select", "Sown: date", "Notes: text", "Shed: relation", "Photos: files", "Double: formula", "Shed (text): text",
        "Depth: number",
      ])
    #expect(
      try found.cells(try found.page("By the wall")) == [
        "Area": "5", "State": "Resting", "Crops": "Peas|Leeks", "Sown": "2026-03-02", "Notes": "Water often", "Shed": "North shed", "Photos": "Beds.png", "Depth": "30",
      ])
    #expect(try found.cells(try found.page("Long bed")) == ["Area": "12", "State": "Empty", "Shed (text)": "South shed, Old barn", "Depth": "20"])
    #expect(try found.cells(try found.page("Herbs")) == ["Area": "2", "State": "Empty", "Shed": "South shed", "Depth": "10"])
    #expect(found.warnings == ["changes_ignored Garden/Beds.csv | Double", "relation_as_text Garden/Beds.csv | Shed"])
  }

  @Test func shouldTellFilesThatAreGone() async throws {
    let desk = try ImportDesk()
    let found = try await desk.bring(
      try desk.zip(try Self.files(["Plans/Spring.md": { _ in "" }, "Sheds.csv": { _ in "" }, "Attachments/Beds.png": { _ in "" }]), as: "Workspace.zip"))
    #expect(found.warnings(.missingPage).map(\.file).sorted() == ["Plans", "Plans/Spring.md", "Sheds.csv"])
    #expect(!found.warnings(.attachmentMissing).isEmpty)
    #expect(found.outcome.missing.map(\.name) == ["Beds.png"])
    #expect(found.outline.contains("  -North shed"))
    // A link shows the title of its page, so that is what is left of it.
    #expect(found.lines(try found.page("Garden")).first == "paragraph Start with Spring.")
  }

  @Test(arguments: ["{\"format\":\"com.shadow.apps.folio.export\",\"version\":2,\"pages\":[]}", "not json", "{\"other\":true}"]) func shouldDoWithoutTheRecord(_ record: String)
    async throws
  {
    let desk = try ImportDesk()
    let found = try await desk.bring(try desk.zip(try Self.files(["folio.json": { _ in record }]), as: "Workspace.zip"))
    #expect(found.plan.origin == .files)
    #expect(found.warnings.contains("record_unreadable folio.json"))
    #expect(found.outline == ["Garden", "  #Beds", "    -By the wall", "    -Long bed", "    -Pots", "/Plans", "  Spring", "#Sheds", "  -North shed", "  -South shed"])
    let garden = try found.page("Garden")
    #expect(found.tags[garden.page.id] == ["outside", "every day"])
    #expect(garden.page.summary == "What grows where")
    #expect(found.lines(garden).last == "database_view -> Beds")
    let cells = try found.cells(try found.page("By the wall"))
    #expect((cells["Size"], cells["Sown"], cells["Photos"], cells["Shed"]) == ("4.5", "2026-03-02", "Beds.png", "North shed"))
  }

  /// The record is a file like any other and may say anything.
  @Test func shouldNotTrustTheRecord() async throws {
    let desk = try ImportDesk()
    let (a, b, c, d) = (PageID(UUID()), PageID(UUID()), PageID(UUID()), PageID(UUID()))
    func page(_ id: PageID, _ title: String, _ container: PageContainer, _ variant: PageVariant = .page) -> PageRecord {
      PageRecord(id: id, variant: variant, createdAt: 1, title: title, place: PagePlace(container, rank: .first))
    }
    // Pages in one another, a path out of the archive, one page twice, properties of another database.
    let property = PropertyRecord(id: PropertyID(UUID()), database: b, name: "Odd", type: .number, rank: .first)
    let sidecar = ExportSidecar(
      roots: [a],
      items: [
        ExportSidecar.Item(page(a, "A", .page(b)), path: "A.md"), ExportSidecar.Item(page(b, "B", .page(a)), path: "B.md"),
        ExportSidecar.Item(page(c, "C", .workspace), path: "../../etc/passwd"), ExportSidecar.Item(page(a, "A again", .workspace), path: "C.md"),
        ExportSidecar.Item(page(d, "D", .workspace, .database), table: "D.csv", database: DatabaseContent(properties: [property, property])),
      ], files: ["../secret": FileReference(blob: .random(), name: "secret", type: "public.data", bytes: 1)])
    let found = try await desk.bring(
      try desk.zip(
        ["A.md": Data("one".utf8), "B.md": Data("two".utf8), "C.md": Data("three".utf8), "D.csv": Data("Name,Odd\nx,1\n".utf8), "folio.json": sidecar.encoded()], as: "Odd.zip"))
    #expect(found.bundle.pages.count == 5)
    #expect(Set(found.bundle.pages.values.flatMap { found.lines($0) }) == ["paragraph one", "paragraph two", "paragraph three"])
    #expect(found.columns(try found.page("D")) == ["Odd: number"])
    #expect(found.warnings.contains("missing_page ../../etc/passwd"))
  }

  /// A part of a workspace names pages that stayed behind. In the same workspace they are still there.
  @Test func shouldKeepWaysToPagesOfTheWorkspace() async throws {
    let desk = try ImportDesk()
    let home = try await desk.desk.addPage("Home")
    let id = PageID(UUID())
    let link = InlineSpan("home", InlineStyle(target: .page(home)))
    let text = "# Out\n\nBack home\n"
    let sidecar = ExportSidecar(
      roots: [id],
      items: [
        ExportSidecar.Item(
          PageRecord(id: id, createdAt: 1, title: "Out", place: PagePlace(.page(home), rank: .first)), path: "Out.md", digest: sha256Hex(Data(text.utf8)),
          blocks: [
            BlockBranch(Block(.paragraph, RichText([InlineSpan("Back "), link]))),
            BlockBranch(PageLinks.block(showing: home, variant: .known(.page), view: nil, id: BlockID(UUID()))),
          ])
      ])
    let archive = try desk.zip(["Out.md": Data(text.utf8), "folio.json": sidecar.encoded()], as: "Out.zip")
    let here = try await desk.bring(archive)
    #expect(try here.page("Out").blocks.branches.first?.block.text.spans.last?.style.target == InlineTarget.page(home))
    #expect(try here.page("Out").blocks.branches.last?.block.attributes.page == home)
    // Elsewhere the page is not known, and the file's own words are taken.
    let other = try ImportDesk(seed: 7)
    let there = try await other.bring(archive)
    #expect(there.lines(try there.page("Out")) == ["paragraph Back home"])
  }

  /// A link of the export to a file that is gone leads nowhere, but one the owner wrote is theirs, wherever it leads.
  @Test func shouldTellTheExportsLinksFromTheOwners() async throws {
    let desk = try ImportDesk()
    let (garden, shed) = (PageID(UUID()), PageID(UUID()))
    let text = "[shed](Garden/Shed.md), [pier](Attachments/Pier.png), [mine](notes/list.txt), [disk](file:///Users/me/list.txt), [up](../Garden/Shed.md)\n"
    let page = PageRecord(id: garden, createdAt: 1, title: "Garden", place: PagePlace(.workspace, rank: .first))
    let sidecar = ExportSidecar(
      roots: [garden],
      items: [
        ExportSidecar.Item(page, path: "Garden.md", folder: "Garden", digest: sha256Hex(Data(text.utf8))),
        ExportSidecar.Item(PageRecord(id: shed, createdAt: 1, title: "Shed", place: PagePlace(.page(garden), rank: .first)), path: "Garden/Shed.md"),
      ], files: ["Attachments/Pier.png": FileReference(blob: .random(), name: "Pier.png", type: "public.png", bytes: 1)])
    func bring(_ text: String, as name: String) async throws -> ImportedContent {
      try await desk.bring(try desk.zip(["Garden.md": Data(text.utf8), "folio.json": sidecar.encoded()], as: name))
    }
    let same = try await bring(text, as: "Same.zip")
    #expect(
      same.lines(try same.page("Garden")) == [
        "paragraph shed, pier, [mine|notes/list.txt], [disk|file:///Users/me/list.txt], [up|../Garden/Shed.md]"
      ])
    #expect(
      same.warnings.filter { !$0.hasPrefix("missing_page") } == [
        "attachment_missing Garden.md | Attachments/Pier.png", "link_target_missing Garden.md | Garden/Shed.md",
      ])
    // Words that were changed may name any file beside them.
    let changed = try await bring(text + "\n[new](notes/new.md)\n", as: "Changed.zip")
    #expect(changed.lines(try changed.page("Garden")) == ["paragraph shed, pier, mine, [disk|file:///Users/me/list.txt], up", "paragraph new"])
    #expect(changed.warnings(.linkTargetMissing).map(\.detail).contains("notes/new.md"))
  }
}
