import Foundation
import ShadowCore
import ShadowSync
import Synchronization
import Testing

@testable import FolioCore

@Suite("Exporter", TestTimeLimit.standard)
struct ExporterTests {
  private static func titles(_ desk: TestDesk, _ scope: ExportScope) async throws -> [String] { try await desk.printed(scope).pages.map(\.title) }

  @Test func shouldTakeThePagesItIsAskedFor() async throws {
    let desk = try TestDesk()
    let a = try await desk.addPage("a")
    let b = try await desk.addPage("b", in: .page(a))
    let c = try await desk.addPage("c", in: .page(b))
    let gone = try await desk.addPage("gone", in: .page(b))
    try await desk.addPage("inside gone", in: .page(gone))
    try await desk.change(gone) { $0.trashedAt = 1 }
    #expect(try await Self.titles(desk, .pages([a], withSubpages: true)) == ["a", "b", "c"])
    #expect(try await Self.titles(desk, .pages([a], withSubpages: false)) == ["a"])
    #expect(try await Self.titles(desk, .pages([c, a, c], withSubpages: true)) == ["a", "b", "c"])
    #expect(try await Self.titles(desk, .pages([c, a], withSubpages: false)) == ["c", "a"])
    #expect(try await Self.titles(desk, .pages([gone], withSubpages: true)) == ["gone", "inside gone"], "a page can be exported from the trash")
    #expect(try await desk.export(.pages([a], withSubpages: true)).warning(.trashLeftOut)?.count == 1)
  }

  @Test func shouldTakeTheRowsOfADatabaseWithIt() async throws {
    let rich = try await RichWorkspace.make()
    #expect(try await Self.titles(rich.desk, .pages([rich.tasks.id], withSubpages: false)) == ["Tasks", "Write, \"quoted\""])
    #expect(try await rich.desk.exporter().overview(of: .database(rich.tasks.id)).counts == ExportResult.Counts(databases: 1, rows: 2, attachments: 1))
  }

  @Test func shouldRefuseMoreThanAnArchiveHolds() async throws {
    let desk = try TestDesk()
    let files = ["One", "Two"].map { FileReference(blob: .random(), name: $0, type: "public.data", bytes: .max) }
    try await desk.addPage("Page", files.map { file in BlockBranch(.with(.file) { $0.file = file }) })
    #expect(try await desk.exporter().overview(of: .workspace).attachmentBytes == .max)
    let folder = try ArchiveFolder()
    #expect(await reason { _ = try await desk.exporter().export(.workspace, as: .html, to: folder.url, fetching: nil) } == .backupTooLarge)
    #expect(folder.names == [])
  }

  @Test func shouldRefuseWhatIsNotThere() async throws {
    let desk = try TestDesk()
    let folder = try ArchiveFolder()
    let page = try await desk.addPage("Page")
    let exporter = desk.exporter()
    let missing = PageID.new()
    #expect(await reason { _ = try await exporter.export(.pages([], withSubpages: true), as: .markdown, to: folder.url, fetching: nil) } == .exportEmpty)
    #expect(
      await reason { _ = try await exporter.export(.pages([missing], withSubpages: true), as: .markdown, to: folder.url, fetching: nil) } == FolioError.absent(missing.ref).reason)
    #expect(await reason { _ = try await exporter.export(.database(missing), as: .csv, to: folder.url, fetching: nil) } == FolioError.absent(missing.ref).reason)
    #expect(await reason { _ = try await exporter.export(.database(page), as: .csv, to: folder.url, fetching: nil) } == FolioError.page(.notADatabase, page).reason)
    let empty = try TestDesk()
    #expect(await reason { _ = try await empty.exporter().export(.workspace, as: .markdown, to: folder.url, fetching: nil) } == .exportEmpty)
    #expect(folder.names == [])
  }

  @Test func shouldFindAWayOutOfALoop() async throws {
    let desk = try TestDesk()
    let a = try await desk.addPage("a")
    let b = try await desk.addPage("b", in: .page(a))
    try await desk.change(a) { $0.place = PagePlace(.page(b), rank: .first) }
    for scope in [ExportScope.workspace, .pages([b], withSubpages: true), .pages([a, b], withSubpages: true)] {
      #expect(try await Set(Self.titles(desk, scope)) == ["a", "b"])
      let files = try await desk.export(scope)
      let sidecar = try files.sidecar()
      #expect(sidecar.roots.count == 1 && sidecar.items.count == 2)
      #expect(sidecar.items.first?.page.place.container == .workspace)
      expectNone(try HTMLExportTests.brokenLinks(in: await desk.export(scope, as: .html)))
    }
  }

  @Test func shouldSayWhichAttachmentsAreMissing() async throws {
    let desk = try TestDesk()
    let here = try await desk.workspace.addFile(Data("here".utf8), name: "a.txt", type: "public.plain-text")
    let same = try await desk.workspace.addFile(Data("other".utf8), name: "a.txt", type: "public.plain-text")
    let distant = FileReference(blob: .random(), name: "far.txt", type: "public.plain-text", bytes: 3)
    let page = try await desk.addPage("Page", [here, same, distant, here].map { file in BlockBranch(.with(.file) { $0.file = file }) })
    let scope = ExportScope.pages([page], withSubpages: true)
    let without = try await desk.export(scope)
    #expect(without.result.missing == [MissingAttachment(id: distant.blob, name: "far.txt")])
    #expect(without.paths == ["Attachments/a 2.txt", "Attachments/a.txt", "Page.md", "folio.json"])
    #expect(try without.text("Page.md").hasSuffix("[a.txt](Attachments/a.txt)\n\n[a.txt](Attachments/a%202.txt)\n\nfar.txt\n\n[a.txt](Attachments/a.txt)\n"))
    #expect(try await desk.exporter().overview(of: scope).distantAttachments == 1)

    let folder = try ArchiveFolder()
    let file = folder.file("fetched")
    try Data("far".utf8).write(to: file)
    let asked = LockedStrings()
    let with = try await desk.export(
      scope,
      source: { blob in
        asked.append(blob.description)
        return blob == distant.blob ? file : nil
      })
    #expect(with.result.missing.isEmpty && with.entries["Attachments/far.txt"] == Data("far".utf8))
    #expect(asked.all == [distant.blob.description], "what is on this device is asked for nowhere else")

    let left = try await desk.export(scope) { $0.includesAttachments = false }
    #expect(left.paths == ["Page.md"])
    #expect(left.warning(.attachmentsLeftOut)?.count == 3)
    #expect(left.result.missing.isEmpty)
  }

  @Test func shouldReplaceNoFile() async throws {
    let desk = try TestDesk()
    let page = try await desk.addPage("Page")
    let folder = try ArchiveFolder()
    try Data("mine".utf8).write(to: folder.file("page.md"))
    let exporter = desk.exporter()
    for _ in 0..<2 { _ = try await exporter.export(.pages([page], withSubpages: true), as: .markdown, to: folder.url, fetching: nil) }
    #expect(folder.names == ["Page 2.md", "Page.md", "page.md"] || folder.names == ["Page 2.md", "Page 3.md", "page.md"], "a disk may tell letter cases apart")
    #expect(try Data(contentsOf: folder.file("page.md")) == Data("mine".utf8))
    let inner = folder.url.appending(path: "new/folder", directoryHint: .isDirectory)
    let result = try await exporter.export(.pages([page], withSubpages: true), as: .markdown, to: inner, fetching: nil)
    #expect(result.url.deletingLastPathComponent().lastPathComponent == "folder")
  }

  @Test func shouldLeaveNothingBehindWhenItStops() async throws {
    let rich = try await RichWorkspace.make()
    let folder = try ArchiveFolder()
    let exporter = rich.desk.exporter()
    for format in ExportFormat.allCases {
      for stage in [ExportProgress.Stage.reading, .attachments, .writing] where format != .csv || stage != .attachments {
        let task = Task {
          try await exporter.export(.workspace, as: format, to: folder.url, fetching: nil) { progress in if progress.stage == stage { withUnsafeCurrentTask { $0?.cancel() } } }
        }
        #expect(await reason { _ = try await task.value } == .backupCancelled, "\(format) in \(stage)")
        #expect(folder.names == [])
      }
    }
    let file = folder.file("taken")
    try Data().write(to: file)
    #expect(await reason { _ = try await exporter.export(.workspace, as: .markdown, to: file, fetching: nil) } == .backupFile)
    #expect(folder.names == ["taken"])
  }

  @Test func shouldTellHowFarItIs() async throws {
    let rich = try await RichWorkspace.make()
    let folder = try ArchiveFolder()
    let seen = Mutex([ExportProgress]())
    _ = try await rich.desk.exporter().export(.workspace, as: .markdown, to: folder.url, fetching: nil) { progress in seen.withLock { $0.append(progress) } }
    let steps = seen.withLock { $0 }
    #expect(Set(steps.map(\.stage)) == [.reading, .attachments, .writing])
    for stage in Set(steps.map(\.stage)) {
      let part = steps.filter { $0.stage == stage }
      #expect(part.last?.fraction == 1)
      #expect(part.map(\.completed) == part.map(\.completed).sorted())
    }
  }

  @Test func shouldWriteTheSameFilesTwice() async throws {
    let rich = try await RichWorkspace.make()
    for format in ExportFormat.allCases {
      let (first, second) = (try await rich.desk.export(.workspace, as: format), try await rich.desk.export(.workspace, as: format))
      #expect(first.entries == second.entries)
      #expect(first.result.bytes == second.result.bytes)
    }
    #expect(try await rich.desk.printed(.workspace) == rich.desk.printed(.workspace))
  }

  @Test func shouldShowOnlyWhatAViewShows() async throws {
    let tasks = try await TaskDatabase.make()
    let desk = tasks.desk
    for (title, status) in [("one", 0), ("two", 1), ("three", 2), ("four", 0)] {
      try await tasks.add(title, [tasks.status: .option(tasks.statuses[status]), tasks.due: .day(DatabaseDay.today)])
    }
    let hidden = tasks.statuses[0].text
    let board = try await desk.addView("Board", of: tasks.id, .board) { $0.grouping = GroupingRule(.property(tasks.status), hidden: [hidden]) }
    let calendar = try await desk.addView("Calendar", of: tasks.id, .calendar)
    func view(_ database: PageID, _ view: ViewID?) -> BlockBranch {
      BlockBranch(
        .with(.databaseView) { attributes in
          attributes.page = database
          attributes.view = view
        })
    }
    let trashed = try await desk.newDatabase("Trashed")
    try await desk.change(trashed) { $0.trashedAt = 1 }
    let page = try await desk.addPage("Page", [view(tasks.id, board), view(tasks.id, calendar), view(trashed, nil), view(.new(), nil)])
    let files = try await desk.export(.pages([page], withSubpages: true)) { $0.includesProperties = false }
    expect(
      try files.text("Page.md"),
      is: """
        # Page

        Tasks

        | Name | Status |
        | --- | --- |
        | two | Doing |
        | three | Done |

        Tasks

        | Name | Due |
        | --- | --- |
        | one | Mar 9, 2026 |
        | two | Mar 9, 2026 |
        | three | Mar 9, 2026 |
        | four | Mar 9, 2026 |

        """)
    #expect(files.warning(.linksOutside)?.count == 4)
    #expect(files.warning(.databaseViews)?.count == 2)
    #expect(files.result.counts == ExportResult.Counts(pages: 1))
  }

  @Test func shouldLoseNothingTwoDevicesLeftOutOfPlace() async throws {
    let desk = try TestDesk()
    func row(_ cells: [String: RichText]) -> Block { .with(.tableRow) { $0.cells = cells } }
    let table = Block.with(.table) { $0.tableColumns = [TableColumn(id: "a")] }
    let page = try await desk.addPage(
      "Page",
      [
        BlockBranch(table, [BlockBranch(row(["a": "one", "b": "taken away"]), [BlockBranch(.text(.paragraph, "in a row"))]), BlockBranch(.text(.paragraph, "in a table"))]),
        BlockBranch(row(["x": "alone", "y": "too"])), BlockBranch(.text(.paragraph, "between")), BlockBranch(Block(.column), [BlockBranch(.text(.paragraph, "in a column"))]),
        BlockBranch(Block(.columns), [BlockBranch(.text(.paragraph, "without a column"))]), BlockBranch(Block(.divider), [BlockBranch(.text(.paragraph, "under a line"))]),
      ])
    try await desk.addPage("Second")
    let words = ["one", "taken away", "in a row", "in a table", "alone", "too", "between", "in a column", "without a column", "under a line"]
    let (files, differences, _) = try await desk.roundTrip(.workspace)
    expectNone(differences)
    let site = try await desk.export(.workspace, as: .html)
    let document = try await desk.printed(.pages([page], withSubpages: true))
    expectNone(PrintDocumentTests.problems(in: document))
    let lines = PrintDocumentTests.lines(document.pages[0].blocks).joined(separator: "\n")
    for word in words {
      #expect(try files.text("Page.md").contains(word))
      #expect(try site.text("Page.html").contains(word))
      #expect(lines.contains(word), "\(word) in \(lines)")
    }
  }

  @Test func shouldGiveARowAPageWhereItHasMoreThanATableShows() async throws {
    let desk = try TestDesk()
    let database = try await desk.newDatabase()
    let icon = try await desk.workspace.addFile(Data([0xFF, 0xD8, 0xFF, 0]), name: "", type: "public.jpeg").blob
    let row = try await desk.databases.addRow(to: database, title: "Row")
    try await desk.databases.addRow(to: database, title: "Plain")
    try await desk.change(row) { $0.icon = .image(icon) }
    let files = try await desk.export(.workspace)
    #expect(files.paths == ["Attachments/File.jpg", "Tasks.csv", "folio.json"], "a Markdown file could say no more than the table")
    #expect(files.warning(.icons)?.isKeptForImport == true)
    #expect(try await desk.export(.workspace, as: .html).paths == ["Attachments/File.jpg", "Tasks.html", "Tasks/Row.html", "index.html", "style.css"])
    let document = try await desk.printed(.workspace)
    expectNone(PrintDocumentTests.problems(in: document))
    #expect(document.pages.map(\.title) == ["Tasks", "Row"])
  }

  @Test func shouldLeaveOutValuesItCannotWorkOut() async throws {
    let desk = try TestDesk()
    let database = try await desk.newDatabase()
    var config = PropertyConfig()
    config.formula = "1 +"
    _ = try await desk.databases.addProperty(PropertyDraft("Broken", .formula, config: config), to: database)
    try await desk.databases.addRow(to: database, title: "Row")
    for format in ExportFormat.allCases {
      let files = try await desk.export(.database(database), as: format, formulas: FormulaEngine.compile)
      #expect(files.warning(.valueErrors)?.count == 1, "\(format)")
    }
  }
}
