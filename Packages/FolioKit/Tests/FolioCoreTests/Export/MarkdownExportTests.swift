import Foundation
import ShadowCore
import ShadowSync
import ShadowTestSupport
import Testing

@testable import FolioCore

@Suite("Markdown export", TestTimeLimit.standard)
struct MarkdownExportTests {
  @Test func shouldMirrorTheWorkspaceInFolders() async throws {
    let rich = try await RichWorkspace.make()
    let files = try await rich.desk.export(.workspace)
    #expect(
      files.paths == [
        "Archive/", "Archive/Old Notes.md", "Attachments/File.png", "Attachments/Report.pdf", "Attachments/Sea & Sky.png", "Home.md", "Home/Guide- Start - Here.md",
        "Home/Tasks.csv",
        "Home/Tasks/Write, quoted.md", "People.csv", "folio.json",
      ])
    #expect(files.result.url.lastPathComponent == "Workspace.zip")
    #expect(files.result.counts == ExportResult.Counts(pages: 4, databases: 2, rows: 3, attachments: 3))
    expect(
      try files.text("Home.md"),
      is: """
        ---
        title: Home
        icon: 🏠
        tags:
          - work
          - two words
        created: 2026-03-09T09:00
        edited: 2026-03-09T09:00
        summary: "Where it: all starts"
        ---

        # Home

        See [Guide: Start / Here](Home/Guide-%20Start%20-%20Here.md) and [Guide: Start / Here](Home/Guide-%20Start%20-%20Here.md#first-steps) by Mar 9, 2026, red

        ![The sea](Attachments/Sea%20%26%20Sky.png)

        [Report.pdf](Attachments/Report.pdf)

        1. One
           1. Inner
        2. Two

        - [x] Done

        <!-- folio:callout -->
        > [!NOTE]
        > Careful
        >
        > Inside

        [Tasks](Home/Tasks.csv)

        | Name | Status |
        | --- | --- |
        | Read | To Do |
        | [Write, "quoted"](Home/Tasks/Write%2C%20quoted.md) | Doing |

        <!-- folio:columns -->
        <!-- folio:column 300 -->

        Left

        <!-- folio:column 700 -->

        Right

        <!-- /folio:columns -->

        """)
    expect(
      try files.text("Home/Tasks.csv").replacing("\u{FEFF}", with: "").replacing("\r\n", with: "\n"),
      is: """
        Name,Notes,Points,Priority,Labels,Status,Due,Urgent,People,Files
        "Write, ""quoted""\","Two bold
        lines",2.5,High,"Work, Home",Doing,2026-03-09,Yes,Ada,Attachments/Report.pdf
        Read,,1,,,To Do,,No,,

        """)
    expect(
      try files.text("Home/Tasks/Write, quoted.md"),
      is: """
        ---
        title: Write, "quoted"
        tags:
          - work
        created: 2026-03-09T09:00
        edited: 2026-03-09T09:00
        Notes: "Two bold\\nlines"
        Points: 2.5
        Priority: High
        Labels:
          - Work
          - Home
        Status: Doing
        Due: 2026-03-09
        Urgent: Yes
        People:
          - Ada
        Files:
          - Attachments/Report.pdf
        ---

        # Write, "quoted"

        The row's text.

        """)
  }

  @Test func shouldSayWhatMarkdownHasNoPlaceForAndKeepItForAnImport() async throws {
    let rich = try await RichWorkspace.make()
    let files = try await rich.desk.export(.workspace)
    #expect(files.result.warnings.map(\.code) == [.colors, .cellStyles, .dates, .icons, .pageDetails, .pictureSizes, .databaseViews])
    #expect(files.result.warnings.filter { !$0.isKeptForImport }.isEmpty)
    #expect(files.warning(.icons)?.count == 2)
    #expect(files.warning(.icons)?.pages.map(\.title) == ["Home", "Guide: Start / Here"])
    let bare = try await rich.desk.export(.workspace) { $0.includesProperties = false }
    #expect(bare.entries[ExportSidecar.fileName] == nil)
    #expect(bare.result.warnings.map(\.code) == [.colors, .cellStyles, .dates, .icons, .pictureSizes, .databaseViews, .savedViews])
    #expect(bare.result.warnings.filter(\.isKeptForImport).isEmpty)
    #expect(try bare.text("Archive/Old Notes.md") == "# Old Notes\n\nKept.\n")
  }

  @Test func shouldBringEverythingBackFromItsFiles() async throws {
    let rich = try await RichWorkspace.make()
    let (files, differences, fromText) = try await rich.desk.roundTrip(.workspace)
    expectNone(differences)
    #expect(fromText == 2, "the guide is linked to by one of its blocks and the home page has a view")
    #expect(try files.sidecar().items.map(\.page.title) == ["Home", "Guide: Start / Here", "Tasks", "Write, \"quoted\"", "Read", "Archive", "Old Notes", "People", "Ada"])
  }

  @Test func shouldKeepOfASampleWhatItsFilesCannotSay() async throws {
    let sample = try await SampleWorkspace(TestDesk())
    let (files, differences, _) = try await sample.desk.roundTrip(.workspace, formulas: FormulaEngine.compile)
    expectNone(differences)
    #expect(files.warning(.trashLeftOut)?.count == 1)
    #expect(files.warning(.templatesLeftOut)?.count == 1)
    #expect(files.warning(.templatesLeftOut)?.isKeptForImport == false)
    #expect(files.entries["Attachments/Picture.png"] == Data("a picture".utf8))
  }

  @Test func shouldWriteOnePageAsOneFile() async throws {
    let desk = try TestDesk()
    let page = try await desk.addPage("A: page", [BlockBranch(.text(.paragraph, "Red", InlineStyle(color: .red)))])
    try await desk.addPage("Inside", in: .page(page))
    let files = try await desk.export(.pages([page], withSubpages: false))
    #expect(files.paths == ["A- page.md"])
    expect(try files.text("A- page.md"), is: "---\ntitle: \"A: page\"\ncreated: 2026-03-09T09:00\nedited: 2026-03-09T09:00\n---\n\n# A: page\n\nRed\n")
    #expect(files.warning(.colors)?.isKeptForImport == false, "one file has no record beside it")
    #expect(files.result.bytes == files.entries["A- page.md"]?.count)
    #expect(try await desk.export(.pages([page], withSubpages: true)).paths == ["A- page.md", "A- page/Inside.md", "folio.json"])
  }

  @Test func shouldTellNamesApart() async throws {
    let desk = try TestDesk()
    for title in ["Same", "same", "Séance", "Seance", "Attachments", "folio.json", "", "../up", "CON", "a/b\\c", "Notes.md", String(repeating: "é", count: 400)] {
      try await desk.addPage(title, [BlockBranch(.text(.paragraph, title))])
    }
    let first = try await desk.addPage("Notes")
    try await desk.addPage("Inner", in: .page(first))
    let (files, differences, _) = try await desk.roundTrip(.workspace)
    expectNone(differences)
    #expect(Set(files.paths.map { $0.lowercased() }).count == files.paths.count)
    #expect(files.paths.allSatisfy { ArchiveName.isSafePath($0) && $0.split(separator: "/").allSatisfy { $0.utf8.count <= 255 } })
    #expect(files.paths.contains("Attachments 2.md"))
    #expect(files.paths.contains("Notes-md.md"))
    #expect(files.paths.contains("Untitled.md"))
  }

  @Test func shouldPutWhatIsNestedTooDeepFurtherUp() async throws {
    let desk = try TestDesk()
    var parent = PageContainer.workspace
    for index in 0..<40 { parent = .page(try await desk.addPage("Level \(index) with a name of some length", in: parent)) }
    let (files, differences, _) = try await desk.roundTrip(.workspace)
    expectNone(differences)
    #expect(files.paths.count == 41)
    #expect(files.paths.allSatisfy { $0.utf8.count < 700 })
    #expect((files.warning(.deepFolders)?.count ?? 0) > 20)
  }

  @Test func shouldLeadLinksToWhatIsThere() async throws {
    let desk = try TestDesk()
    let (first, second) = (Block.text(.heading1, "A Title"), Block.text(.heading3, "A title"))
    let line = Block.text(.paragraph, "A line")
    let target = try await desk.addPage("A title", [BlockBranch(first), BlockBranch(.text(.quote, "Q"), [BlockBranch(second)]), BlockBranch(line)])
    let folder = try await desk.addPage("Folder", variant: .folder)
    let outside = try await desk.addPage("Outside")
    let gone = try await desk.addPage("Gone")
    try await desk.change(gone) { $0.trashedAt = 1 }
    func link(_ target: InlineTarget) -> BlockBranch { BlockBranch(.text(.paragraph, "old words", InlineStyle(target: target))) }
    let page = try await desk.addPage(
      "Links", [link(.block(target, first.id)), link(.block(target, second.id)), link(.block(target, line.id)), link(.page(folder)), link(.page(outside)), link(.page(gone))],
      in: .page(folder))
    let files = try await desk.export(.pages([target, folder], withSubpages: true)) { $0.includesProperties = false }
    expect(
      try files.text("Folder/Links.md"),
      is: """
        # Links

        [A title](../A%20title.md#a-title-1)

        [A title](../A%20title.md#a-title-2)

        [A title](../A%20title.md)

        [Folder](../Folder/) <!-- folio:text -->

        Outside

        old words

        """)
    #expect(files.warning(.blockLinks)?.count == 1)
    #expect(files.warning(.linksOutside)?.count == 2)
    #expect(files.warning(.linksOutside)?.pages.map(\.id) == [page])
    expectNone(try await desk.roundTrip(.workspace, [target, folder, outside]).differences)
  }

  @Test func shouldTellRowsApartFromTheirDatabase() async throws {
    let tasks = try await TaskDatabase.make()
    let desk = tasks.desk
    let row = try await tasks.add("Row", [tasks.notes: .words("Note"), tasks.points: .number(3)])
    try await tasks.add("Other")
    let files = try await desk.export(.pages([row], withSubpages: true))
    #expect(files.paths == ["Row.md"])
    #expect(try files.text("Row.md").contains("Notes: Note\nPoints: 3\nStatus: To Do\nUrgent: No\n---"))
    #expect(files.warning(.rowsAlone)?.count == 1)
    #expect(files.result.counts == ExportResult.Counts(rows: 1))
  }

  @Test func shouldGiveEveryPropertyAKeyOfItsOwn() async throws {
    let desk = try TestDesk()
    let database = try await desk.newDatabase()
    var ids = [PropertyID]()
    for name in ["Title", "tags", "Cost", "cost", "Two\nlines", "a: b"] { ids.append(try await desk.databases.addProperty(PropertyDraft(name, .text), to: database)) }
    let names = try await desk.workspace.read { try $0.properties(of: database) }.map(\.name)
    let row = try await desk.databases.addRow(to: database, title: "Row", cells: Dictionary(uniqueKeysWithValues: ids.enumerated().map { ($1, .words("value \($0)")) }))
    try await desk.write([BlockBranch(.text(.paragraph, "Text"))], on: row)
    let files = try await desk.export(.database(database))
    let fields = try MarkdownReader.read(files.text("Tasks/Row.md")).frontMatter
    #expect(Set(fields.map { $0.name.lowercased() }).count == fields.count)
    #expect(fields.filter { $0.text.hasPrefix("value") }.map(\.text) == (0..<6).map { "value \($0)" })
    #expect(try CSVReader.read(files.data("Tasks.csv")).rows.first == ["Name"] + names)
    expectNone(try await desk.roundTrip(.database(database)).differences)
  }

  @Test func shouldWriteWhatSyncedBlocksShow() async throws {
    let desk = try TestDesk()
    let footer = try await desk.addReusable("Footer", ["Thanks"])
    let outer = try await desk.addReusable("Outer", ["Before"])
    try await desk.synced.insert(footer.id, into: outer.root)
    let page = try await desk.addPage("Page")
    try await desk.synced.insert(outer.id, into: page)
    let gone = Block.with(.synced) { $0.template = TemplateID(.v7()) }
    try await desk.edit(page) { $0.insert([BlockBranch(gone), BlockBranch(gone.copy(id: .new()), [BlockBranch(.text(.paragraph, "Left inside"))])], at: BlockPosition(index: 1)) }
    let shown = Block.with(.synced) { $0.template = footer.id }
    try await desk.edit(page) { $0.insert([BlockBranch(shown, [BlockBranch(.text(.paragraph, "Left beside"))])], at: BlockPosition(index: 3)) }
    try await desk.addPage("Second")
    let (files, differences, _) = try await desk.roundTrip(.workspace)
    expectNone(differences)
    #expect(try files.text("Page.md").hasSuffix("# Page\n\nBefore\n\nThanks\n\nLeft inside\n\nThanks\n\nLeft beside\n"))
    #expect(files.warning(.syncedBlocks)?.count == 3)
    #expect(files.warning(.emptySyncedBlocks)?.count == 1)
    #expect(files.result.warnings.filter(\.isKeptForImport).isEmpty, "the reusable blocks are not in the export")
  }

  @Test func shouldKeepBlocksANewerVersionMade() async throws {
    let desk = try TestDesk()
    var attributes = BlockAttributes()
    attributes.members["shape"] = "round"
    let newer = Block(id: .new(), type: StoredChoice(rawValue: "whiteboard"), text: "Words", attributes: attributes, isChecked: false)
    try await desk.addPage("Page", [BlockBranch(newer, [BlockBranch(.text(.paragraph, "Inside"))])])
    try await desk.addPage("Second")
    let (files, differences, _) = try await desk.roundTrip(.workspace)
    expectNone(differences)
    #expect(try files.text("Page.md").contains("Words"))
    #expect(try files.text("Page.md").contains("Inside"))
    #expect(files.warning(.newerContent)?.count == 1)
  }
}

@Suite("Markdown export of random workspaces", TestTimeLimit.property)
struct RandomExportTests {
  @Test(arguments: 0..<6) func shouldBringBackWhateverThereIs(seed: UInt64) async throws {
    var generator = SeededGenerator(seed: seed)
    let desk = try TestDesk(seed: seed + 1)
    _ = try await RandomWorkspace.grow(desk, using: &generator, steps: 60)
    let pages = try await desk.workspace.read { try PageForest(in: $0).live.map(\.id) }
    for page in pages.prefix(12) {
      var trees = RandomTrees(SeededGenerator(seed: generator.next()), generator.chance(0.5) ? .markdown : .html, blocks: 10)
      let branches = trees.branches().linked(to: pages, using: &generator)
      try await desk.edit(page) { $0.insert(branches, at: BlockPosition(index: 0)) }
    }
    let (files, differences, _) = try await desk.roundTrip(.workspace)
    expectNone(differences)
    let named = Set(try files.sidecar().files.values.map(\.blob)).union(files.result.missing.map(\.id))
    #expect(try await desk.exporter().overview(of: .workspace).counts.attachments == named.count, "an attachment is in the archive or told to be missing")
    let site = try await desk.export(.workspace, as: .html)
    expectNone(try HTMLExportTests.brokenLinks(in: site))
    let document = try await desk.printed(.workspace)
    expectNone(PrintDocumentTests.problems(in: document))
  }
}

extension [BlockBranch] {
  /// The links of generated blocks lead to pages there are, and their blocks have the ids blocks have.
  func linked(to pages: [PageID], using generator: inout SeededGenerator) -> [BlockBranch] {
    map { branch in
      var block = branch.block
      func linked(_ text: RichText) -> RichText {
        RichText(
          text.spans.map { span in
            guard case .page = span.style.target else { return span }
            var style = span.style
            style.target = .page(generator.pick(from: pages))
            return InlineSpan(span.text, style)
          })
      }
      block.text = linked(block.text)
      if block.type == .pageLink { block.attributes.page = generator.pick(from: pages) }
      return BlockBranch(block, branch.children.linked(to: pages, using: &generator))
    }
  }
}
