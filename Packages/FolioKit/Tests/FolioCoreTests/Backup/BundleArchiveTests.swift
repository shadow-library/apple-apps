import Foundation
import ShadowCore
import ShadowSync
import ShadowTestSupport
import Testing

@testable import FolioCore

@Suite("BundleArchive", TestTimeLimit.property)
struct BundleArchiveTests {
  private func archive(_ desk: TestDesk) -> BundleArchive { BundleArchive(desk.workspace, appVersion: "1") }

  @Test func shouldBringAPageIntoAnotherWorkspaceWithAllThatIsInIt() async throws {
    let sample = try await SampleWorkspace(try TestDesk())
    let folder = try ArchiveFolder()
    let saved = try await archive(sample.desk).save([sample.root], to: folder.file(BundleArchive.fileName(for: "Project")))
    #expect(folder.names == ["Project.foliopages"])
    #expect(try await BundleArchive.inspect(saved.url) == saved.summary)
    #expect(saved.summary.workspaceName.isEmpty && saved.summary.counts.versions == 0 && saved.summary.counts.pages == 2 && saved.summary.files == 2)

    let other = try TestDesk(seed: 2)
    let target = try await other.addPage("Target")
    let seen = try await archive(other).contents(of: saved.url)
    #expect(seen.roots == [sample.root])
    let copied = try await archive(other).bringIn(from: saved.url, into: .page(target))
    #expect(copied.pages == 4 && copied.templates.isEmpty && copied.missing.isEmpty && copied.leftOut == CopiedContent.LeftOut())
    let bundle = try await other.workspace.read { try $0.bundle(of: copied.roots) }
    #expect(bundle.pages.count == 4)
    #expect(try await other.workspace.read { try $0.pages(in: .page(target)) }.map(\.id) == copied.roots)
    #expect(try await other.workspace.bytes(of: try #require(bundle.files.first).blob) == Data("a picture".utf8))

    let again = try await archive(other).bringIn(from: saved.url)
    #expect(Set(try await other.workspace.read { try $0.bundle(of: again.roots) }.pages.keys).isDisjoint(with: bundle.pages.keys))
  }

  /// Where no folder can be, as for an import from other apps.
  @Test func shouldTurnFoldersIntoPagesThatLeadToWhatIsInThem() async throws {
    let desk = try TestDesk()
    let trips = try await desk.addPage("Trips", variant: .folder)
    let old = try await desk.addPage("Old", in: .page(trips), variant: .folder)
    _ = try await PageWrites(desk.workspace).createDatabase(DatabaseDraft(title: "Costs", viewName: "Table"), in: .page(trips))
    _ = try await desk.addPage("Rome", in: .page(trips))
    _ = try await desk.addPage("Oslo", in: .page(old))
    let folder = try ArchiveFolder()
    let saved = try await archive(desk).save([trips], to: folder.file("a.foliopages"))

    let target = try await desk.addPage("Target")
    let copied = try await archive(desk).bringIn(from: saved.url, into: .page(target))
    let root = try #require(copied.roots.first)
    let inside = try await desk.workspace.read { try $0.pages(in: .page(root)) }
    #expect(try await desk.workspace.read { try $0.page(root)?.variant.known } == .page)
    #expect(inside.map(\.title) == ["Old", "Costs", "Rome"] && inside.map(\.variant.known) == [.page, .database, .page])
    let links = try await desk.blocks(of: root)
    #expect(links.roots.compactMap { links[$0]?.attributes.page } == inside.map(\.id))
    #expect(links.roots.compactMap { links[$0]?.type.known } == [.pageLink, .databaseView, .pageLink])
    let view = try await desk.workspace.read { try $0.views(of: inside[1].id) }.first
    #expect(links.roots.compactMap { links[$0]?.attributes.view } == [try #require(view).id])
    let oslo = try await desk.blocks(of: inside[0].id)
    #expect(oslo.roots.count == 1)

    let shelf = try await desk.addPage("Shelf", variant: .folder)
    for container in [PageContainer.workspace, .page(shelf)] {
      let kept = try #require(try await archive(desk).bringIn(from: saved.url, into: container).roots.first)
      #expect(try await desk.workspace.read { try $0.page(kept)?.variant.known } == .folder)
      #expect(try await desk.blocks(of: kept).roots.isEmpty)
    }
  }

  @Test func shouldLoseNothingOnTheWay() async throws {
    let sample = try await SampleWorkspace(try TestDesk())
    let folder = try ArchiveFolder()
    let saved = try await archive(sample.desk).save([sample.root], to: folder.file("a.foliopages"))
    let seen = try await archive(sample.desk).contents(of: saved.url)
    #expect(seen == (try await sample.desk.workspace.read { try $0.bundle(of: [sample.root]) }))
  }

  @Test func shouldKeepTheOrderAndNestPagesThatAreInsideOneAnother() async throws {
    let desk = try TestDesk()
    let (first, second) = (try await desk.addPage("First"), try await desk.addPage("Second"))
    let inside = try await desk.addPage("Inside", in: .page(first))
    let folder = try ArchiveFolder()
    let saved = try await archive(desk).save([second, inside, first, second], to: folder.file("a.foliopages"))
    let copied = try await archive(desk).bringIn(from: saved.url)
    #expect(copied.pages == 3)
    #expect(try await desk.workspace.read { try $0.pages(in: .workspace) }.map(\.title) == ["First", "Second", "Second", "First"])
    #expect(try await desk.workspace.read { try $0.pages(in: .page(copied.roots[1])) }.map(\.title) == ["Inside"])
  }

  @Test func shouldSaveEveryPageChosenHoweverTheyAreNested() async throws {
    let desk = try TestDesk()
    let outer = try await desk.addPage("Outer")
    let between = try await desk.addPage("Between", in: .page(outer))
    let inner = try await desk.addPage("Inner", in: .page(between))
    let (first, second) = (try await desk.addPage("First"), try await desk.addPage("Second"))
    try await desk.workspace.write { moment, transaction in
      try PageRecord.edit(between, in: &transaction) { $0.trashedAt = moment.millis }
      try PageRecord.edit(first, in: &transaction) { $0.place = PagePlace(.page(second), rank: .first) }
      try PageRecord.edit(second, in: &transaction) { $0.place = PagePlace(.page(first), rank: .first) }
    }
    let folder = try ArchiveFolder()
    let saved = try await archive(desk).save([inner, outer, first, second], to: folder.file("a.foliopages"))
    let bundle = try await archive(desk).contents(of: saved.url)
    #expect(Set(bundle.pages.keys) == [inner, outer, first, second])
    #expect(bundle.roots == [inner, outer, min(first, second)])
  }

  @Test func shouldSaveATemplateAndPauseItWhereItArrives() async throws {
    let sample = try await SampleWorkspace(try TestDesk())
    let folder = try ArchiveFolder()
    let saved = try await archive(sample.desk).save([], templates: [sample.template, sample.template], to: folder.file("a.foliopages"))
    #expect(saved.summary.counts.templates == 1 && saved.summary.counts.pages == 0 && saved.summary.files == 1)
    let other = try TestDesk(seed: 2)
    let copied = try await archive(other).bringIn(from: saved.url)
    #expect(copied.roots.isEmpty && copied.templates.count == 1)
    let template = try #require(try await other.workspace.read { try $0.templates() }.first)
    #expect(template.id == copied.templates.first && template.name == "Weekly" && template.destination == nil && template.recurrence?.isPaused == true)
    #expect(try await other.workspace.read { try $0.page(template.root) }?.place.container == .template(template.id))
    #expect(try await other.blocks(of: template.root).count == 1)
    let twice = try await archive(other).bringIn(from: saved.url)
    #expect(try await other.workspace.read { try $0.templates() }.sorted { $0.rank < $1.rank }.map(\.id) == copied.templates + twice.templates)
  }

  @Test func shouldSaveAPageOutOfTheTrash() async throws {
    let sample = try await SampleWorkspace(try TestDesk())
    let folder = try ArchiveFolder()
    let saved = try await archive(sample.desk).save([sample.trashed], to: folder.file("a.foliopages"))
    let copied = try await archive(sample.desk).bringIn(from: saved.url)
    #expect(try await sample.desk.workspace.read { try $0.isLive(copied.roots[0]) })
  }

  @Test func shouldTellItsFilesFromBackups() async throws {
    let sample = try await SampleWorkspace(try TestDesk())
    let folder = try ArchiveFolder()
    let backup = try await BackupExporter(sample.desk.workspace, appVersion: "1").export(to: folder.file("a.foliobackup"))
    let archive = archive(sample.desk)
    await expect(code: .backupOtherFormat) { _ = try await archive.bringIn(from: backup.url) }
    await expect(code: .absent) { _ = try await archive.save([PageID(UUID.v7())], to: folder.file("b.foliopages")) }
    #expect(folder.names == ["a.foliobackup"])
  }

  @Test func shouldSaveAGeneratedBundle() async throws {
    let desk = try TestDesk()
    let folder = try ArchiveFolder()
    let bundle = ContentBundleTests.sample(desk.workspace.moment())
    let saved = try await archive(desk).save(bundle, to: folder.file("a.foliopages"))
    #expect(try await archive(desk).contents(of: saved.url) == bundle)
    #expect(try await desk.workspace.read { try $0.all(PageRecord.self) }.isEmpty)
  }
}
