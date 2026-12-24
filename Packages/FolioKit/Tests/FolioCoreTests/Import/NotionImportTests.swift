import Foundation
import Testing

@testable import FolioCore

@Suite("Import from Notion", TestTimeLimit.standard)
struct NotionImportTests {
  private static let home = "Field notes 1a2b3c4d5e6f408192a3b4c5d6e7f809"
  private static let trips = "Trips 2b3c4d5e6f704192a3b4c5d6e7f8091a"
  private static let outline = [
    "Field notes", "  #Trips", "    -Harbour walk", "    -Old mill", "    -Old mill", "    -Only a line",
    "  Everything there is to know about the tides before setting out in a small boat", "  #Places", "    -North pier", "    -Quiet bay",
  ]

  private static func markdown() throws -> [String: Data] { try ImportDesk.files(of: "notion-markdown") }

  @Test func shouldKeepThePagesOfAMarkdownExport() async throws {
    let desk = try ImportDesk()
    let found = try await desk.bring(try desk.zip(try Self.markdown(), as: "Export-1.zip"))
    #expect(found.plan.origin == .notion)
    #expect(found.plan.suggestedTitle == "Export-1")
    #expect(found.outline == Self.outline)
    #expect(
      found.lines(try found.page("Field notes")) == [
        "paragraph Notes from the coast, with bold, italic and code. Start with [Harbour walk|Harbour walk].",
        "database_view -> Trips",
        "callout 💡 Bring a tide table.",
        "todo- Buy a chart",
        "todo+ Charge the lamp",
        "  paragraph It takes a night.",
        "code v = \\sqrt{g d}",
        "image <map.png>",
        "paragraph [A picture on the web|https://pictures.example/sea.png]",
        "paragraph Lost page",
        "page_link -> Harbour walk",
        "page_link -> Everything there is to know about the tides before setting out in a small boat",
        "database_view -> Places",
      ])
    let walk = try found.page("Harbour walk")
    #expect(found.lines(walk) == ["paragraph Along the quay and back.", "paragraph Remember: bring gloves", "image <photo.png>"])
    let picture = try #require(walk.blocks.branches.last?.block.attributes.file)
    #expect((picture.width, picture.height) == (6, 2))
    #expect(try await found.content(of: picture) == Self.markdown()["\(Self.home)/\(Self.trips)/Harbour walk 4d5e6f70819243b4c5d6e7f8091a2b3c/photo.png"])
    #expect(
      found.warnings == [
        "equation_as_code \(Self.home).md",
        "link_target_missing \(Self.home).md | Field%20notes%201a2b3c4d5e6f408192a3b4c5d6e7f809/Lost%20page%20a3b4c5d6e7f8491a2b3c4d5e6f708192.md",
        "remote_picture \(Self.home).md | https://pictures.example/sea.png",
        "views_not_included \(Self.home)/Places 3c4d5e6f708142a3b4c5d6e7f8091a2b_all.csv",
        "views_not_included \(Self.home)/\(Self.trips)_all.csv",
      ])
  }

  @Test func shouldKeepTheRowsWithTheirValues() async throws {
    let desk = try ImportDesk()
    let found = try await desk.bring(try desk.zip(try Self.markdown(), as: "Export.zip"))
    let trips = try found.page("Trips")
    #expect(
      found.columns(trips) == [
        "Date: date", "Kind: multi_select", "Done: checkbox", "Length: number", "Photos: files", "Place: relation", "Guide: text", "Created: created_time",
      ])
    #expect(try #require(trips.database?.views.first).columns.map(\.isVisible) == [true, true, true, false, false, false, false, false, false])
    #expect(
      try found.cells(try found.page("Harbour walk")) == [
        "Date": "2026-03-04", "Kind": "Walk|Coast", "Done": "yes", "Length": "4.5", "Photos": "photo.png", "Guide": "Ana",
      ])
    // Two pages of one name are told apart by their values.
    let (long, short) = (try found.page("Old mill", 0), try found.page("Old mill", 1))
    #expect(try found.cells(long)["Date"] == "2026-03-05/2026-03-06")
    #expect(found.lines(long) == ["paragraph The long way."])
    #expect(try found.cells(short)["Date"] == "2026-04-01")
    #expect(found.lines(short) == ["paragraph The short way."])
    #expect(try found.page("Harbour walk").page.createdAt == 1_767_346_200_000)
    #expect(try found.page("Only a line").blocks.branches.isEmpty)
    // Both sides of a relation are in the export; one of them shows what the other holds.
    #expect(try found.cells(try found.page("North pier")) == ["Trips": "Harbour walk|Old mill", "Visits": "2"])
    let held = try #require(try found.page("Places").database?.properties.first { $0.name == "Trips" })
    let shown = try #require(trips.database?.properties.first { $0.name == "Place" })
    #expect(held.config.relatedDatabase == trips.page.id)
    #expect(shown.config.relatedDatabase == (try found.page("Places").page.id))
    #expect(shown.config.mirrors == held.id)
  }

  @Test func shouldReadAnExportInPartsAndNested() async throws {
    let files = try Self.markdown()
    let desk = try ImportDesk()
    let halves = [files.filter { $0.key.count % 2 == 0 }, files.filter { $0.key.count % 2 == 1 }]
    let parts = try halves.enumerated().map { try Data(contentsOf: try desk.zip($1, as: "ExportBlock-77-Part-\($0 + 1).zip")) }
    let nested = try desk.zip(["ExportBlock-77-Part-1.zip": parts[0], "ExportBlock-77-Part-2.zip": parts[1]], as: "Export.zip")
    #expect(try await desk.bring(nested).outline == Self.outline)
    let apart = try await desk.bring(desk.folder.file("ExportBlock-77-Part-1.zip"), desk.folder.file("ExportBlock-77-Part-2.zip"))
    #expect(apart.outline == Self.outline)
    #expect(apart.plan.suggestedTitle == "ExportBlock-77")
  }

  /// Newer exports name folders without the ids, so that two pages of one name share one.
  @Test func shouldFindWhoseContentAFolderWithoutAnIDHolds() async throws {
    let id = /\ [0-9a-f]{32}(?=\/)/
    let desk = try ImportDesk()
    let files = Dictionary(
      uniqueKeysWithValues: try Self.markdown().map { path, data in
        let text = String(data: data, encoding: .utf8).map { $0.replacing(/%20[0-9a-f]{32}(?=\/)/, with: "") }
        return (path.replacing(id, with: ""), path.hasSuffix(".png") ? data : Data((text ?? "").utf8))
      })
    #expect(files.keys.contains("Field notes/Trips/Harbour walk/photo.png"))
    let found = try await desk.bring(try desk.zip(files, as: "Export.zip"))
    #expect(found.outline == Self.outline)
    #expect(try found.cells(try found.page("North pier"))["Trips"] == "Harbour walk|Old mill")
    #expect(found.warnings(.attachmentMissing).isEmpty)
  }

  @Test func shouldKeepWhatAnHTMLExportSays() async throws {
    let desk = try ImportDesk()
    let found = try await desk.bring(try desk.zip(try ImportDesk.files(of: "notion-html"), as: "Export.zip"))
    #expect(found.plan.origin == .notion)
    #expect(found.outline == ["Boat log", "  #Repairs", "    -New sail", "    -Loose cleat"])
    let log = try found.page("Boat log")
    #expect(log.page.icon == .emoji("⛵"))
    guard case .image(let cover, let offset) = log.page.cover else { throw CocoaError(.featureUnsupported) }
    #expect((cover.name, cover.width, offset) == ("cover.png", 8, 300))
    #expect(
      found.lines(log) == [
        "paragraph What the boat needs and when.", "callout ⚓ Check the anchor.", "toggle More", "  paragraph Hidden words.", "columns", "  column", "    paragraph Left",
        "  column", "    paragraph Right", "todo- Paint", "todo+ Grease", "code F = m a", "database_view -> Repairs", "bookmark",
        "paragraph [The sail|New sail] and [a page left behind|https://www.notion.so/Elsewhere-f8091a2b3c4d4e5f80718192a3b4c5d6].",
      ])
    let repairs = try found.page("Repairs")
    #expect(found.columns(repairs) == ["State: status", "Cost: number", "Due: date", "Urgent: checkbox", "Added: created_time"])
    #expect(repairs.database?.options.map(\.name) == ["In progress", "Done"])
    #expect(repairs.database?.options.map(\.color) == [.blue, .green])
    #expect(repairs.database?.options.map(\.group) == [.active, .done])
    let sail = try found.page("New sail")
    #expect(sail.page.icon == .emoji("🧵"))
    #expect(sail.page.createdAt == 1_767_346_200_000)
    #expect(try found.cells(sail) == ["State": "In progress", "Cost": "820.5", "Due": "2026-04-02", "Urgent": "yes"])
    #expect(found.warnings == ["equation_as_code Boat log b4c5d6e7f8094a2b8c4d5e6f708192a3.html", "skipped_file index.html", "views_not_included Repairs"])
  }

  @Test func shouldKeepOnlyTheResultsOfFormulas() async throws {
    func row(_ kind: String, _ name: String, _ value: String) -> String { "<tr class=\"property-row property-row-\(kind)\"><th>\(name)</th><td>\(value)</td></tr>" }
    func page(_ title: String, _ sum: String, _ latest: String) -> String {
      "<html><head><title>\(title)</title></head><body><article class=\"page sans\"><header><h1 class=\"page-title\">\(title)</h1><table class=\"properties\"><tbody>"
        + row("formula", "Sum", sum) + row("rollup", "Latest", latest) + row("person", "Owner", "<span class=\"user\">Ana</span>")
        + "</tbody></table></header><div class=\"page-body\"></div></article></body></html>"
    }
    let ids = ["11112222333344445555666677778888", "21112222333344445555666677778888", "31112222333344445555666677778888"]
    let table =
      "<html><head><title>Costs</title></head><body><article class=\"page sans\"><header><h1 class=\"page-title\">Costs</h1></header><div class=\"page-body\">"
      + "<table class=\"collection-content\"><thead><tr><th>Name</th><th>Sum</th><th>Latest</th><th>Owner</th></tr></thead><tbody>"
      + "<tr><td class=\"cell-title\"><a href=\"Costs%20\(ids[0])/One%20\(ids[1]).html\">One</a></td><td>12</td><td>new</td><td><span class=\"user\">Ana</span></td></tr>"
      + "<tr><td class=\"cell-title\"><a href=\"Costs%20\(ids[0])/Two%20\(ids[2]).html\">Two</a></td><td>30</td><td>old</td><td></td></tr>"
      + "</tbody></table></div></article></body></html>"
    let desk = try ImportDesk()
    let found = try await desk.bring(
      try desk.zip(
        ["Costs \(ids[0]).html": table, "Costs \(ids[0])/One \(ids[1]).html": page("One", "12", "new"), "Costs \(ids[0])/Two \(ids[2]).html": page("Two", "30", "old")],
        as: "Export.zip"))
    #expect(found.outline == ["#Costs", "  -One", "  -Two"])
    #expect(found.columns(try found.page("Costs")).prefix(2) == ["Sum: number", "Latest: text"])
    #expect(try found.cells(try found.page("Two"))["Sum"] == "30")
    #expect(found.warnings(.computedValues).map(\.detail) == ["Sum", "Latest"])
  }

  @Test func shouldKeepTheLinksInACell() async throws {
    let ids = ["11112222333344445555666677778888", "21112222333344445555666677778888"]
    let row =
      "<tr><td class=\"cell-title\"><a href=\"Tools%20\(ids[0])/Saw%20\(ids[1]).html\">Saw</a></td>"
      + "<td>see <a href=\"Gone.html\">the list</a>, <a href=\"Tools%20\(ids[0])/Saw%20\(ids[1]).html\">itself</a> or <a href=\"https://saws.example\">the shop</a></td></tr>"
    let table =
      "<html><head><title>Tools</title></head><body><article class=\"page sans\"><header><h1 class=\"page-title\">Tools</h1></header><div class=\"page-body\">"
      + "<table class=\"collection-content\"><thead><tr><th>Name</th><th>Notes</th></tr></thead><tbody>\(row)</tbody></table></div></article></body></html>"
    let saw =
      "<html><head><title>Saw</title></head><body><article class=\"page sans\"><header><h1 class=\"page-title\">Saw</h1></header><div class=\"page-body\"><p>Sharp.</p></div></article></body></html>"
    let desk = try ImportDesk()
    let found = try await desk.bring(try desk.zip(["Tools \(ids[0]).html": table, "Tools \(ids[0])/Saw \(ids[1]).html": saw], as: "Export.zip"))
    let page = try found.page("Saw")
    let notes = try #require(try found.page("Tools").database?.properties.first)
    guard case .text(let text) = page.cells[notes.id] else { throw CocoaError(.featureUnsupported) }
    #expect(text.plain == "see the list, itself or the shop")
    #expect(text.spans.compactMap(\.style.target) == [.page(page.page.id), .url("https://saws.example")])
    #expect(found.warnings(.linkTargetMissing).map(\.detail) == ["Gone.html"])
  }

  @Test func shouldKeepADatabaseWithoutPagesOfItsRows() async throws {
    let desk = try ImportDesk()
    let found = try await desk.bring(try desk.zip(["Boats 0123456789abcdef0123456789abcdef.csv": "\u{FEFF}Name,Length\nUntitled,4\nSkiff,5\n"], as: "Export.zip"))
    #expect(found.outline == ["#Boats", "  -", "  -Skiff"])
    #expect(try found.cells(try found.page("Skiff")) == ["Length": "5"])
  }

  /// A guess is told, and nothing is lost by it.
  @Test func shouldTellRowsThatCannotBeToldApart() async throws {
    let ids = (0..<3).map { "\($0)1112222333344445555666677778888" }
    let desk = try ImportDesk()
    let found = try await desk.bring(
      try desk.zip(
        [
          "Log \(ids[0]).csv": "Name,Kind\nDay,A\nDay,A\n", "Log \(ids[0])/Day \(ids[1]).md": "# Day\n\nKind: A\n\nfirst\n",
          "Log \(ids[0])/Day \(ids[2]).md": "# Day\n\nKind: A\n\nsecond\n",
        ], as: "Export.zip"))
    #expect(found.outline == ["#Log", "  -Day", "  -Day"])
    #expect(found.warnings(.unclearRows).map(\.count) == [1])
    #expect(Set(found.lines(try found.page("Day", 0)) + found.lines(try found.page("Day", 1))) == ["paragraph first", "paragraph second"])
  }

  @Test(arguments: [
    ("Trips 2b3c4d5e6f704192a3b4c5d6e7f8091a", "Trips", "2b3c4d5e6f704192a3b4c5d6e7f8091a", false),
    ("Trips 2b3c4d5e6f704192a3b4c5d6e7f8091a_all", "Trips", "2b3c4d5e6f704192a3b4c5d6e7f8091a", true),
    ("Trips 2b3c4d5e-6f70-4192-a3b4-c5d6e7f8091a", "Trips", "2b3c4d5e6f704192a3b4c5d6e7f8091a", false),
    ("2b3c4d5e6f704192a3b4c5d6e7f8091a", "", "2b3c4d5e6f704192a3b4c5d6e7f8091a", false), ("Trips 2b3c", "Trips 2b3c", nil, false), ("Overall_all", "Overall_all", nil, false),
  ]) func shouldReadNames(_ stem: String, _ title: String, _ id: String?, _ isWhole: Bool) {
    let name = NotionName(stem)
    #expect((name.title, name.id, name.isWhole) == (title, id, isWhole))
  }
}
