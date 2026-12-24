import Foundation
import ShadowCore
import Testing

@testable import FolioCore

@Suite("CSV export", TestTimeLimit.quick)
struct CSVExportTests {
  @Test func shouldWriteADatabaseAsOneTable() async throws {
    let rich = try await RichWorkspace.make()
    let shown = try await rich.desk.export(.database(rich.tasks.id), as: .csv)
    #expect(shown.paths == ["Tasks.csv"])
    let rows = try CSVReader.read(shown.data("Tasks.csv")).rows
    #expect(rows[0] == ["Name", "Notes", "Points", "Priority", "Labels", "Status", "Due", "Urgent", "People", "Files", "Tags", "Created", "Edited"])
    #expect(
      rows[1] == [
        "Write, \"quoted\"", "Two bold\nlines", "2.5", "High", "Work, Home", "Doing", "Mar 9, 2026", "Yes", "Ada", "Report.pdf", "work", "Mar 9, 2026 at 9:00\u{202F}AM",
        "Mar 9, 2026 at 9:00\u{202F}AM",
      ])
    #expect(shown.result.warnings.map(\.code) == [.cellStyles, .savedViews, .textLeftOut, .attachmentsLeftOut])
    let stored = try await rich.desk.export(.database(rich.tasks.id), as: .csv) { $0.values = .data }
    #expect(try CSVReader.read(stored.data("Tasks.csv")).rows[1][6...] == ["2026-03-09", "Yes", "Ada", "Report.pdf", "work", "2026-03-09T09:00", "2026-03-09T09:00"])
  }

  @Test func shouldWriteEveryDatabaseOfAScope() async throws {
    let rich = try await RichWorkspace.make()
    let files = try await rich.desk.export(.workspace, as: .csv)
    #expect(files.paths == ["People.csv", "Tasks.csv"])
    #expect(files.result.counts == ExportResult.Counts(databases: 2, rows: 3))
    #expect(files.warning(.textLeftOut)?.pages.map(\.title) == ["Home", "Guide: Start / Here", "Write, \"quoted\"", "Archive", "Old Notes"])
  }

  @Test func shouldKeepWordsFromBeingFormulas() async throws {
    let desk = try TestDesk()
    let database = try await desk.newDatabase()
    try await desk.databases.addRow(to: database, title: "=1+1")
    let plain = try await desk.export(.database(database), as: .csv)
    let safe = try await desk.export(.database(database), as: .csv) { $0.protectsFormulas = true }
    #expect(try CSVReader.read(plain.data("Tasks.csv")).rows[1][0] == "=1+1")
    #expect(try CSVReader.read(safe.data("Tasks.csv")).rows[1][0] != "=1+1")
  }

  @Test func shouldRefusePagesWithoutADatabase() async throws {
    let desk = try TestDesk()
    let page = try await desk.addPage("Page")
    let folder = try ArchiveFolder()
    #expect(await reason { _ = try await desk.exporter().export(.pages([page], withSubpages: true), as: .csv, to: folder.url, fetching: nil) } == .exportNoDatabase)
    #expect(folder.names == [])
  }
}
