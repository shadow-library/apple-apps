import FolioCore
import Foundation
import ShadowAppShell
import Testing

@testable import Folio

@MainActor
@Suite("ImportReader", TestTimeLimit.standard)
struct ImportReaderTests {
  @Test("should send a backup chosen alone to be restored, even one too damaged to be recognized")
  func shouldRestoreABackup() async throws {
    let bench = try ImportBench()
    let whole = try await bench.backup()
    let damaged = try bench.write("nothing of the kind", as: "Broken.foliobackup")
    for url in [whole, damaged] {
      guard case .backup(let found) = try await ImportReader(workspace: bench.workspace).sort(ImportFiles([url]), { _ in }) else {
        Issue.record("\(url.lastPathComponent) was not taken for a backup")
        continue
      }
      #expect(found == url)
    }
  }

  @Test("should set a backup and a damaged file of pages aside by name and go on with the rest")
  func shouldSetAside() async throws {
    let bench = try ImportBench()
    let draft = try await bench.draft(
      try await bench.backup(), try bench.write("not an archive", as: "Broken.foliopages"), try await bench.pages(), try bench.write("# Loose\n", as: "Loose.md"))
    #expect(draft.findings.first { $0.kind == .backupAside }?.places.map(\.file) == ["Whole.foliobackup"])
    #expect(draft.findings.first { $0.kind == .pagesUnreadable }?.places.map(\.file) == ["Broken.foliopages"])
    #expect(draft.outline.lines.map(\.title) == ["Loose", "Saved", "Under it"])
    #expect(draft.totals.pages == 3)
    #expect(draft.totals.templates == 1)
    #expect(draft.suggestedTitle == nil)
  }

  @Test("should say why a single file cannot be read, in words the owner knows")
  func shouldRefuseASingleFile() async throws {
    let bench = try ImportBench()
    let broken = try bench.write("not an archive", as: "Broken.foliopages")
    let error = await #expect(throws: FolioError.self) { try await bench.draft(broken) }
    let words = try #require(error.map { FolioErrors.presented($0, headline: ImportErrors.headline) })
    #expect(words.headline == ImportErrors.headline(.backupFormat))
  }

  @Test("should name the one other file that is gone when there are saved pages to go on with")
  func shouldNameWhatIsGone() async throws {
    let bench = try ImportBench()
    let gone = bench.folder.appending(path: "Gone.md", directoryHint: .notDirectory)
    let draft = try await bench.draft(try await bench.pages(), gone)
    #expect(draft.findings.contains { $0.kind == .warning(.unreadableFile) && $0.places.map(\.file) == ["Gone.md"] })
    #expect(draft.outline.lines.map(\.title) == ["Saved", "Under it"])
    #expect(!draft.isEmpty)
  }

  @Test("should read a folder with its name, its pages and what it cannot follow, and read its dates once told how")
  func shouldReadAFolder() async throws {
    let bench = try ImportBench()
    let notes = try bench.notes()
    let draft = try await bench.draft(notes)
    #expect(draft.suggestedTitle == "Notes")
    #expect(draft.totals.databases == 1)
    #expect(draft.totals.rows == 2)
    #expect(draft.hasPlainTables)
    #expect(draft.findings.contains { $0.kind == .warning(.linkTargetMissing) })
    #expect(draft.findings.contains { $0.kind == .warning(.unclearDates) })
    let told = try await bench.draft(notes, choices: ImportChoices(dayOrder: .dayFirst))
    #expect(!told.findings.contains { $0.kind == .warning(.unclearDates) })
  }
}
