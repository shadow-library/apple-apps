import FolioCore
import Foundation
import ShadowStore
import Testing

@testable import Folio

@MainActor
@Suite("ImportRun", TestTimeLimit.standard)
struct ImportRunTests {
  @Test("should put files and saved pages under one new folder, and lead to it")
  func shouldGatherInAFolder() async throws {
    let bench = try ImportBench()
    let draft = try await bench.draft(try await bench.pages(), try bench.write("# Loose\n", as: "Loose.md"))
    let result = try await bench.run(draft, folder: "From elsewhere").start { _ in }
    #expect(try await bench.titles() == ["From elsewhere"])
    let folder = try #require(result.roots.first)
    #expect(result.roots.count == 1)
    #expect(try await bench.titles(in: .page(folder)) == ["Loose", "Saved"])
    #expect(result.templates.count == 1)
    #expect(result.place == .page(folder))
  }

  @Test("should put everything into the page that was chosen, where a new folder becomes a page")
  func shouldImportIntoAPage() async throws {
    let bench = try ImportBench()
    let parent = try await PageWrites(bench.workspace).createPage(PageDraft(title: "Parent")).page
    let draft = try await bench.draft(try await bench.pages(), try bench.write("# Loose\n", as: "Loose.md"))
    let loose = try await bench.run(draft, into: .page(parent)).start { _ in }
    #expect(try await bench.titles(in: .page(parent)) == ["Loose", "Saved"])
    #expect(loose.place == .page(parent))
    let gathered = try await bench.run(draft, into: .page(parent), folder: "Together").start { _ in }
    let page = try #require(gathered.roots.first)
    #expect(try await bench.workspace.read { try $0.page(page)?.variant.known } == .page)
  }

  @Test("should leave nothing behind when a later file fails")
  func shouldTakeBackAFailure() async throws {
    let bench = try ImportBench()
    let saved = try await bench.pages()
    let draft = try await bench.draft(try bench.write("# Loose\n", as: "Loose.md"), saved)
    try FileManager.default.removeItem(at: saved)
    for folder in [nil, "Together"] {
      do {
        _ = try await bench.run(draft, folder: folder).start { _ in }
        Issue.record("The missing file was not noticed")
      } catch {
        #expect(!error.leftSome)
        #expect(!ImportErrors.isCancellation(error.cause))
      }
      #expect(try await bench.titles().isEmpty)
      #expect(try await bench.trashed() == 0)
      #expect(try await bench.templates() == 0)
    }
  }

  @Test("should keep a page the owner put among the new ones when they are taken back")
  func shouldKeepWhatIsNotItsOwn() async throws {
    let bench = try ImportBench()
    let writes = PageWrites(bench.workspace)
    let (mine, notes) = (try await writes.createPage(PageDraft(title: "Mine")).page, try await writes.createPage(PageDraft(title: "Notes")).page)
    let draft = try await bench.draft(try await bench.pages(), try bench.write("# Loose\n", as: "Loose.md"))
    let result = try await bench.run(draft, folder: "Together").start { _ in }
    let folder = try #require(result.roots.first)
    let inside = try await bench.workspace.read { try $0.pages(in: .page(folder)) }
    let saved = try #require(inside.first { $0.title == "Saved" }).id
    _ = try await writes.move([mine], to: .page(folder), at: .last)
    _ = try await writes.move([notes], to: .page(saved), at: .last)
    #expect(await !ImportRun.takeBack(result, from: bench.workspace), "the review has to say that some of it is left")
    #expect(try await bench.titles() == ["Together"])
    #expect(try await bench.titles(in: .page(folder)) == ["Saved", "Mine"])
    #expect(try await bench.titles(in: .page(saved)) == ["Under it", "Notes"])
    #expect(try await bench.trashed() == 0)
    #expect(try await bench.templates() == 0)
  }

  @Test("should add nothing when it is stopped")
  func shouldStop() async throws {
    let bench = try ImportBench()
    let draft = try await bench.draft(try bench.notes(), try await bench.pages())
    let run = bench.run(draft, folder: "Notes")
    let work = Task {
      withUnsafeCurrentTask { $0?.cancel() }
      _ = try await run.start { _ in }
    }
    let error = await #expect(throws: ImportStopped.self) { try await work.value }
    #expect(error.map { ImportErrors.isCancellation($0.cause) } == true)
    #expect(try await bench.titles().isEmpty)
    #expect(try await bench.trashed() == 0)
  }

  @Test("should take the tags it made back when it is given up, and leave them with the pages in the trash when it is undone")
  func shouldKeepTagsWithTheirPages() async throws {
    let bench = try ImportBench()
    try await TagWrites(bench.workspace).create("mine")
    func tags() async throws -> [String] { try await bench.workspace.read { try $0.tags() }.map(\.name).sorted() }
    let draft = try await bench.draft(try bench.write("---\ntags: [Mine, new]\n---\n# Tagged\n", as: "Tagged.md"))
    let first = try await bench.run(draft).start { _ in }
    #expect(first.tags.count == 1)
    #expect(try await tags() == ["mine", "new"])
    _ = try await ImportUndo(workspace: bench.workspace, result: first).undo()
    #expect(try await tags() == ["mine", "new"])
    try await PageWrites(bench.workspace).deleteForever(first.roots)
    try await TagWrites(bench.workspace).deleteUnused(first.tags)

    let second = try await bench.run(draft).start { _ in }
    #expect(try await tags() == ["mine", "new"])
    #expect(await ImportRun.takeBack(second, from: bench.workspace))
    #expect(try await tags() == ["mine"])
  }

  @Test("should undo a whole import into the trash and bring it back again")
  func shouldUndo() async throws {
    let bench = try ImportBench()
    _ = try await PageWrites(bench.workspace).createPage(PageDraft(title: "Mine"))
    let draft = try await bench.draft(try await bench.pages(), try bench.write("# Loose\n", as: "Loose.md"))
    let undo = ImportUndo(workspace: bench.workspace, result: try await bench.run(draft).start { _ in })
    #expect(try await bench.titles() == ["Mine", "Loose", "Saved"])
    let taken = try await undo.undo()
    #expect(try await bench.titles() == ["Mine"])
    #expect(try await bench.trashed() == 2)
    #expect(try await bench.templates() == 0)
    try await undo.redo(taken)
    #expect(try await bench.titles() == ["Mine", "Loose", "Saved"])
    #expect(try await bench.templates() == 1)
  }

  @Test("should leave the templates of a database's rows with the database when an import is undone")
  func shouldKeepRowTemplatesWithTheirDatabase() async throws {
    let bench = try ImportBench()
    let other = try ImportBench()
    let writes = PageWrites(other.workspace)
    let database = try await writes.createDatabase(DatabaseDraft(title: "Tasks", viewName: "Table"), in: .workspace).page
    _ = try await TemplateWrites(other.workspace).create(from: try await writes.createRow(in: database, titled: "Bug"), named: "Bug")
    let url = bench.folder.appending(path: "Tasks.foliopages", directoryHint: .notDirectory)
    _ = try await BundleArchive(other.workspace, appVersion: "1.0").save([database], to: url)

    let result = try await bench.run(try await bench.draft(url)).start { _ in }
    #expect(try await bench.templates() == 1)
    #expect(result.templates.isEmpty)
    let taken = try await ImportUndo(workspace: bench.workspace, result: result).undo()
    try await PageWrites(bench.workspace).restore(taken.pages)
    #expect(try await bench.templates() == 1)
    #expect(await ImportRun.takeBack(result, from: bench.workspace))
    #expect(try await bench.templates() == 0)
  }

  @Test("should undo what is still there, and bring back only what that took away")
  func shouldUndoAfterTheOwnerWentOn() async throws {
    let bench = try ImportBench()
    let writes = PageWrites(bench.workspace)
    let draft = try await bench.draft(try await bench.pages(), try bench.write("# Loose\n", as: "Loose.md"))
    let result = try await bench.run(draft).start { _ in }
    let (loose, saved) = (try #require(result.roots.first), try #require(result.roots.last))
    let undo = ImportUndo(workspace: bench.workspace, result: result)
    try await writes.trash([loose])
    let taken = try await undo.undo()
    #expect(taken.pages == [saved])
    #expect(try await bench.titles().isEmpty)
    #expect(try await bench.templates() == 0)
    try await undo.redo(taken)
    #expect(try await bench.titles() == ["Saved"], "what the owner put in the trash stays there")

    try await writes.trash([saved])
    try await writes.deleteForever([loose, saved])
    let rest = try await undo.undo()
    #expect(rest.pages.isEmpty && !rest.isEmpty)
    #expect(try await bench.templates() == 0)
    try await undo.redo(rest)
    #expect(try await bench.templates() == 1)
  }

  @Test("should back up before a large import and not before a small one")
  func shouldKnowALargeImport() {
    var totals = ImportTotals()
    totals.pages = ImportSafeguard.largeRecords - 1
    #expect(!ImportSafeguard.isNeeded(for: totals))
    totals.rows = 1
    #expect(ImportSafeguard.isNeeded(for: totals))
  }
}
