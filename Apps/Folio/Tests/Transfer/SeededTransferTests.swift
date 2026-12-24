import FolioCore
import Foundation
import ShadowAppShell
import Testing

@testable import Folio

/// What the UI flows read on the screens after they exported, backed up and restored the workspace they are seeded with, asked of the same models here, where it runs
/// without a device.
@Suite("The UI tests’ workspace, out and back in", TestTimeLimit.standard)
@MainActor
struct SeededTransferTests {
  private struct Expected {
    let kind: ExportKind
    let name: String
    var canBeShown = false
  }

  /// What the flows look for on the screens of a workspace that came back.
  nonisolated private struct Contents: Equatable {
    let name: String
    let statistics: WorkspaceStatistics
    let titles: [String]
    let isGardenFavorite: Bool
    let versionsOfTrip: Set<VersionID>
    let conflicts: Int
    let trashed: [PageID]

    static func of(_ workspace: FolioWorkspace) async throws -> Contents {
      let (garden, trip, list) = (SeededTransferTests.page("garden-redesign"), SeededTransferTests.page("trip-plan"), SeededTransferTests.page("shopping-list"))
      return try await workspace.read { reads in
        Contents(
          name: try reads.settings().name, statistics: try WorkspaceStatistics.load(in: reads), titles: try reads.pages(in: .workspace).map(\.title),
          isGardenFavorite: try reads.page(garden)?.favorite != nil, versionsOfTrip: Set(try reads.versions(of: trip).map(\.id)), conflicts: try reads.conflicts(on: list).count,
          trashed: try TrashList.load(in: reads).items.map(\.id))
      }
    }
  }

  nonisolated private static let scenario = FolioUITestScenario.workspace

  private func seeded(_ bench: TransferBench) async throws -> FolioWorkspace {
    let workspace = try bench.workspace("Seeded", at: FolioUITestScenario.now)
    try await FolioUITestSeed(workspace).seed(Self.scenario)
    return workspace
  }

  nonisolated private static func page(_ key: String) -> PageID { scenario.id(key) }
  private func page(_ key: String) -> PageID { Self.page(key) }

  private func model(_ request: ExportRequest, _ workspace: FolioWorkspace, _ bench: TransferBench) async -> ExportModel {
    let model = ExportModel(request: request, workspace: workspace, defaults: bench.defaults, locale: Locale(identifier: "en_US"))
    await model.look()
    return model
  }

  private func file(_ model: ExportModel) async throws -> ExportOutcome? {
    model.export()
    try await LibraryBench.until { model.phase != .working }
    guard case .done(let outcome) = model.phase else {
      Issue.record("There is no \(model.choices.kind.rawValue) file: \(model.phase)")
      return nil
    }
    return outcome
  }

  /// The table of `FolioExports.Subject.files`.
  private func check(_ expected: [Expected], of request: ExportRequest) async throws {
    let bench = try TransferBench()
    let workspace = try await seeded(bench)
    #expect(await model(request, workspace, bench).kinds == expected.map(\.kind))
    for expected in expected {
      let model = await model(request, workspace, bench)
      model.choices.kind = expected.kind
      await model.look()
      guard let outcome = try await file(model) else { continue }
      #expect(outcome.file.name == expected.name, "\(expected.kind)")
      #expect(ExportKind.hasPreview(outcome.file) == expected.canBeShown, "\(expected.kind)")
      #expect(outcome.missing.isEmpty && !outcome.lacksNewerChanges, "\(expected.kind)")
      #expect(await self.model(request, workspace, bench).choices.kind == expected.kind, "the next export starts with \(expected.kind)")
    }
  }

  @Test("should export a page and the pages inside it in every format")
  func shouldExportAPage() async throws {
    try await check(
      [
        Expected(kind: .pdf, name: "Garden Redesign.pdf", canBeShown: true), Expected(kind: .markdown, name: "Garden Redesign.zip"),
        Expected(kind: .html, name: "Garden Redesign.zip"), Expected(kind: .pages, name: "Garden Redesign.foliopages"),
      ], of: .pages([page("garden-redesign")]))
  }

  @Test("should export a database in every format")
  func shouldExportADatabase() async throws {
    try await check(
      [
        Expected(kind: .pdf, name: "Tasks.pdf", canBeShown: true), Expected(kind: .markdown, name: "Tasks.zip"), Expected(kind: .html, name: "Tasks.zip"),
        Expected(kind: .csv, name: "Tasks.csv", canBeShown: true), Expected(kind: .pages, name: "Tasks.foliopages"),
      ], of: .pages([page("tasks")]))
  }

  @Test("should export the workspace in every format")
  func shouldExportTheWorkspace() async throws {
    try await check(
      [
        Expected(kind: .backup, name: "Willow House 2026-06-15.foliobackup"), Expected(kind: .pdf, name: "Willow House.pdf", canBeShown: true),
        Expected(kind: .markdown, name: "Willow House.zip"), Expected(kind: .html, name: "Willow House.zip"), Expected(kind: .csv, name: "Willow House.zip"),
      ], of: .workspace)
  }

  @Test("should export a page alone as one file, and ask nothing of a page without others inside it")
  func shouldExportAPageAlone() async throws {
    let bench = try TransferBench()
    let workspace = try await seeded(bench)
    let garden = await model(.pages([page("garden-redesign")]), workspace, bench)
    #expect(garden.subject?.subpages == .asked)
    garden.choices.kind = .markdown
    garden.choices.includesSubpages = false
    await garden.look()
    let alone = try #require(try await file(garden))
    #expect(alone.file.name == "Garden Redesign.md" && ExportKind.hasPreview(alone.file))

    let trip = await model(.print(page("trip-plan")), workspace, bench)
    #expect(trip.kinds == [.pdf] && trip.subject?.subpages == ExportSubject.Subpages.none)
    #expect(try await file(trip)?.file.name == "Trip Plan.pdf")

    let web = await model(.pages([page("trip-plan")]), workspace, bench)
    #expect(web.kinds == [.pdf, .markdown, .html, .pages])
    web.choices.kind = .html
    await web.look()
    let file = try #require(try await file(web)?.file)
    #expect(file.name == "Trip Plan.html" && ExportKind.hasPreview(file))
  }

  @Test("should bring the whole workspace back into an empty one, from the file a UI test picks")
  func shouldRestoreExactly() async throws {
    let bench = try TransferBench()
    let old = try await seeded(bench)
    _ = try await bench.page("Boiler Service", in: old)
    let picked = try pickedBackup(of: try await bench.backup(of: old), in: bench)

    let new = try bench.workspace("New", at: FolioUITestScenario.now)
    let model = RestoreModel(file: picked, workspace: new, backups: bench.backups(of: new))
    await model.check()
    #expect(model.placement == .exactly && model.summary?.listed == 0 && model.summary?.missing.isEmpty == true)
    model.restore()
    try await LibraryBench.until { !model.isBusy }
    guard case .done(let outcome) = model.phase, case .exactly(let restored) = outcome else {
      Issue.record("The backup was not restored: \(model.phase)")
      return
    }
    #expect(outcome.key == "exactly" && restored.missing.isEmpty)
    #expect(try await Contents.of(new) == Contents.of(old))
    let contents = try await Contents.of(new)
    #expect(contents.name == "Willow House" && contents.titles.contains("Boiler Service") && contents.titles.contains("Trip Plan"))
    #expect(contents.isGardenFavorite && contents.trashed == [page("old-ideas")] && contents.conflicts == 1)
    #expect(contents.versionsOfTrip == [Self.scenario.id("trip-plan.automatic"), Self.scenario.id("trip-plan.named")])
    let blocks = try await new.read { [page = page("every-block")] in try $0.blocks(of: page) }
    for key in ["image", "file"] {
      let file = try #require(blocks[Self.scenario.id("every-block.\(key)")]?.attributes.file)
      #expect(try await new.localURL(of: file.blob) != nil, "the \(key) is on this device again")
    }
    let checkup = WorkspaceCheckup(workspace: new)
    await checkup.check()
    #expect(HealthFinding.all(in: try #require(checkup.report)).isEmpty)
  }

  @Test("should bring a backup into a workspace in use as a copy, and keep a backup of what was there")
  func shouldRestoreAsACopy() async throws {
    let bench = try TransferBench()
    let workspace = try await seeded(bench)
    let backups = bench.backups(of: workspace)
    let picked = try pickedBackup(of: try await bench.backup(of: workspace), in: bench)
    let before = try await Contents.of(workspace)
    let there = try await workspace.read { try $0.pages(in: .workspace).map(\.id) }

    let model = RestoreModel(file: picked, workspace: workspace, backups: backups)
    await model.check()
    #expect(model.placement?.key == "copy")
    model.restore()
    try await LibraryBench.until { !model.isBusy }
    guard case .done(let outcome) = model.phase, case .copied(let content) = outcome else {
      Issue.record("The backup was not restored: \(model.phase)")
      return
    }
    #expect(outcome.key == "copied" && content.roots.count == 1)
    let folder = try #require(content.roots.first)
    let (title, inside) = try await workspace.read { reads in (try reads.page(folder)?.title, try reads.pages(in: .page(folder))) }
    let day = FolioUITestScenario.now.formatted(.dateTime.day().month(.wide).year())
    #expect(title?.contains(day) == true, "\(title ?? "")")
    for name in ["Home", "Projects", "Trip Plan", "Tasks"] { #expect(inside.contains { $0.title == name }, "\(name)") }
    #expect(Set(inside.map(\.id)).isDisjoint(with: there), "a copy is another page")
    let after = try await Contents.of(workspace)
    #expect(after.titles.filter { $0 != title } == before.titles && after.trashed == before.trashed && after.versionsOfTrip == before.versionsOfTrip)
    #expect(try await backups.entries().count == 1)
  }

  @Test("should delete a page for good with everything inside it, and all that is in the trash")
  func shouldEmptyTheTrash() async throws {
    let bench = try TransferBench()
    let workspace = try await seeded(bench)
    let garden = ["garden-redesign", "plant-list", "shade-corner", "budget-notes"].map(page)
    try await PageWrites(workspace).trash([garden[0]])
    let list = try await workspace.read { try TrashList.load(in: $0) }
    #expect(Set(list.items.map(\.id)) == [garden[0], page("old-ideas")])
    #expect(list.items.first { $0.id == garden[0] }?.insideCount == 3)
    #expect(try await PageWrites(workspace).emptyTrash().pages == 5)
    #expect(try await Contents.of(workspace).trashed.isEmpty)
    for page in garden { #expect(try await workspace.read { try $0.page(page) } == nil) }
    #expect(try await workspace.read { try ConflictList.count(in: $0) } == 1)
    try await PageWrites(workspace).trash([page("shopping-list")])
    try await PageWrites(workspace).deleteForever([page("shopping-list")])
    #expect(try await workspace.read { try ConflictList.count(in: $0) } == 0, "the conflict goes with its page")
    let fence = try await workspace.read { [fence = page("old-fence")] in try $0.page(fence) }
    #expect(fence?.title == "Old Fence")
  }

  @Test("should keep only the backup that was made last, and say when there is none to pick")
  func shouldKeepTheLastBackupForAUITest() throws {
    let bench = try TransferBench()
    let directory = bench.root.url.appending(path: "Saved", directoryHint: .isDirectory)
    #expect(throws: (any Error).self) { try FolioUITestBackupFile.picked(from: directory).get() }
    for name in ["First.foliobackup", "Second.foliobackup"] {
      let file = bench.root.file(name)
      try Data(name.utf8).write(to: file)
      try FolioUITestBackupFile.save(file, in: directory)
      let picked = try FolioUITestBackupFile.picked(from: directory).get()
      #expect(picked.lastPathComponent == name)
      #expect(try Data(contentsOf: picked) == Data(name.utf8))
    }
    #expect(try FileManager.default.contentsOfDirectory(atPath: directory.path(percentEncoded: false)).count == 1)
  }

  private func pickedBackup(of file: URL, in bench: TransferBench) throws -> URL {
    let directory = bench.root.url.appending(path: "Saved", directoryHint: .isDirectory)
    try FolioUITestBackupFile.save(file, in: directory)
    return try FolioUITestBackupFile.picked(from: directory).get()
  }
}
