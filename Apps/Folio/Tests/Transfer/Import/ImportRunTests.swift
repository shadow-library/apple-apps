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

  @Test("should undo a whole import into the trash and bring it back again")
  func shouldUndo() async throws {
    let bench = try ImportBench()
    _ = try await PageWrites(bench.workspace).createPage(PageDraft(title: "Mine"))
    let draft = try await bench.draft(try await bench.pages(), try bench.write("# Loose\n", as: "Loose.md"))
    let undo = ImportUndo(workspace: bench.workspace, result: try await bench.run(draft).start { _ in })
    #expect(try await bench.titles() == ["Mine", "Loose", "Saved"])
    try await undo.undo()
    #expect(try await bench.titles() == ["Mine"])
    #expect(try await bench.trashed() == 2)
    #expect(try await bench.templates() == 0)
    try await undo.redo()
    #expect(try await bench.titles() == ["Mine", "Loose", "Saved"])
    #expect(try await bench.templates() == 1)
  }

  @Test("should keep a backup of the workspace beside it before a large import, and none before a small one")
  func shouldBackUpFirst() async throws {
    let folder = FileManager.default.temporaryDirectory.appending(path: "import-tests-\(UUID().uuidString)", directoryHint: .isDirectory)
    defer { try? FileManager.default.removeItem(at: folder) }
    let workspace = FolioWorkspace(try FolioStore.open(try #require(FolioVault(directory: folder))))
    let blobs = try #require(workspace.store.blobDirectory)
    let backups = SafetyBackups(workspace, in: try ImportSafeguard.directory(besideBlobs: blobs), appVersion: "1.0")
    try await ImportSafeguard.make(of: workspace)
    #expect(try await backups.entries().isEmpty, "an empty workspace has nothing to keep")
    _ = try await PageWrites(workspace).createPage(PageDraft(title: "Mine"))
    try await ImportSafeguard.make(of: workspace)
    #expect(try await backups.entries().map(\.reason) == [.importing])
    var totals = ImportTotals()
    totals.pages = ImportSafeguard.largeRecords - 1
    #expect(!ImportSafeguard.isNeeded(for: totals))
    totals.rows = 1
    #expect(ImportSafeguard.isNeeded(for: totals))
  }
}
