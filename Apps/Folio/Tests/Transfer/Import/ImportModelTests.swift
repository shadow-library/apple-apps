import FolioCore
import Foundation
import Testing

@testable import Folio

@MainActor
@Suite("ImportModel", TestTimeLimit.standard)
struct ImportModelTests {
  private func services(_ bench: ImportBench) throws -> FolioServices { LibraryServices.make(bench.workspace, defaults: try LibraryBench.defaults()) }

  @Test("should go from files to a review, and from there to pages in a folder of the archive's name")
  func shouldImport() async throws {
    let bench = try ImportBench()
    let model = ImportModel(hold: .none)
    model.read([try bench.notes()], in: bench.workspace)
    #expect(model.isBusy)
    try await LibraryBench.until { model.phase == .review }
    #expect(model.isInFolder)
    #expect(model.folderName == "Notes")
    #expect(model.canImport)
    #expect(model.name == "Notes")
    #expect(try await bench.titles().isEmpty)
    model.start(in: try services(bench))
    try await LibraryBench.until { model.phase == .done }
    #expect(try await bench.titles() == ["Notes"])
    #expect(model.result?.roots.count == 1)
    #expect(!model.leftOut.isEmpty)
    #expect(model.draft == nil)
  }

  @Test("should read the same files again when an answer changes, and keep where they go")
  func shouldReadAgain() async throws {
    let bench = try ImportBench()
    let model = ImportModel(hold: .none)
    model.read([try bench.notes()], in: bench.workspace)
    try await LibraryBench.until { model.phase == .review }
    model.folderTitle = "Trips"
    model.choose(ImportChoices(dayOrder: .dayFirst), in: bench.workspace)
    #expect(model.phase == .review)
    #expect(!model.canImport)
    try await LibraryBench.until { !model.isRereading }
    #expect(model.canImport)
    #expect(model.folderTitle == "Trips")
    #expect(model.draft?.findings.contains { $0.kind == .warning(.unclearDates) } == false)
  }

  @Test("should show a backup's own sheet, and say why a damaged file cannot be read")
  func shouldLeaveTheReview() async throws {
    let bench = try ImportBench()
    let backup = try await bench.backup()
    let model = ImportModel(hold: .none)
    model.read([backup], in: bench.workspace)
    try await LibraryBench.until { model.phase == .restoring(backup) }
    model.read([try bench.write("no archive", as: "Broken.foliopages")], in: bench.workspace)
    try await LibraryBench.until { model.phase == .failed }
    #expect(model.failure != nil)
    #expect(model.canReadAgain)
    model.chooseAgain()
    #expect(model.phase == .choosing)
    #expect(model.failure == nil)
    #expect(model.name == nil)
  }

  @Test("should go back to the review and say that nothing was added when an import fails")
  func shouldReviewAgainAfterAFailure() async throws {
    let bench = try ImportBench()
    let file = try bench.write("# Loose\n", as: "Loose.md")
    let saved = try await bench.pages()
    let model = ImportModel(hold: .none)
    model.read([file, saved], in: bench.workspace)
    try await LibraryBench.until { model.phase == .review }
    try FileManager.default.removeItem(at: saved)
    model.start(in: try services(bench))
    try await LibraryBench.until { model.phase == .review }
    #expect(model.failure != nil)
    #expect(model.isNothingAdded)
    #expect(!model.leftSome)
    #expect(model.canImport)
    #expect(try await bench.titles().isEmpty)
  }

  @Test("should say that an import was stopped, without an error")
  func shouldStop() async throws {
    let bench = try ImportBench()
    let model = ImportModel(hold: .none)
    model.read([try bench.notes()], in: bench.workspace)
    try await LibraryBench.until { model.phase == .review }
    model.start(in: try services(bench))
    model.stop()
    #expect(model.isStopping)
    try await LibraryBench.until { model.phase == .review }
    #expect(model.failure == nil)
    #expect(model.isNothingAdded)
    #expect(try await bench.titles().isEmpty)
    #expect(try await bench.trashed() == 0)
  }

  @Test("should read a dropped file again after it failed, since its copy is the only one there is")
  func shouldReadADroppedFileAgain() async throws {
    let bench = try ImportBench()
    let folder = FileManager.default.temporaryDirectory.appending(path: "Dropped/\(UUID().uuidString)", directoryHint: .isDirectory)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    let copy = folder.appending(path: "Saved.foliopages", directoryHint: .notDirectory)
    try Data("no archive".utf8).write(to: copy)
    let model = ImportModel(hold: .none)
    model.read([copy], in: bench.workspace)
    try await LibraryBench.until { model.phase == .failed }
    try FileManager.default.removeItem(at: copy)
    try FileManager.default.copyItem(at: try await bench.pages(), to: copy)
    model.readAgain(in: bench.workspace)
    try await LibraryBench.until { model.phase == .review }
    #expect(model.lines.map(\.title) == ["Saved", "Under it"])
    model.close()
    try await LibraryBench.until { !FileManager.default.fileExists(atPath: folder.path(percentEncoded: false)) }
  }

  @Test("should keep the device awake only while it works")
  func shouldHoldWhileWorking() async throws {
    let bench = try ImportBench()
    var held = 0
    var times = 0
    let model = ImportModel(
      hold: WakeHold {
        held += 1
        times += 1
        return { held -= 1 }
      })
    model.read([try bench.notes()], in: bench.workspace)
    try await LibraryBench.until { model.phase == .review && held == 0 }
    #expect(times == 1)
  }

  @Test("should fold the pages of the review")
  func shouldFold() async throws {
    let bench = try ImportBench()
    let model = ImportModel(hold: .none)
    model.read([try bench.notes()], in: bench.workspace)
    try await LibraryBench.until { model.phase == .review }
    let all = model.lines.count
    let parent = try #require(model.lines.first { $0.hasChildren })
    model.setOpen(false, parent)
    #expect(model.lines.count < all)
    model.setOpen(true, parent)
    #expect(model.lines.count == all)
  }

  @Test("should go back to how the files on screen were read when reading them again fails, however often an answer changed")
  func shouldKeepTheAnswersThatWereRead() async throws {
    let bench = try ImportBench()
    let notes = try bench.notes()
    let model = ImportModel(hold: .none)
    model.read([notes], in: bench.workspace)
    try await LibraryBench.until { model.phase == .review }
    try FileManager.default.removeItem(at: notes)
    model.choose(ImportChoices(dayOrder: .dayFirst), in: bench.workspace)
    model.choose(ImportChoices(dayOrder: .monthFirst), in: bench.workspace)
    try await LibraryBench.until { !model.isRereading }
    #expect(model.failure != nil)
    #expect(model.choices == ImportChoices())
    #expect(model.canImport)
  }

  @Test("should read nothing once its sheet has closed, and let go of what another app handed over too late")
  func shouldReadNothingOnceClosed() async throws {
    let bench = try ImportBench()
    let folder = FileManager.default.temporaryDirectory.appending(path: "Dropped/\(UUID().uuidString)", directoryHint: .isDirectory)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    let late = folder.appending(path: "Late.md", directoryHint: .notDirectory)
    try Data("# Late\n".utf8).write(to: late)
    let model = ImportModel(hold: .none)
    model.close()
    model.read([late], in: bench.workspace)
    #expect(model.phase == .choosing && !model.isBusy)
    try await LibraryBench.until { !FileManager.default.fileExists(atPath: folder.path(percentEncoded: false)) }
  }
}
