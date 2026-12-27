import Foundation
import ShadowCore
import ShadowStore
import ShadowSync
import ShadowTestSupport
import Synchronization
import Testing

@testable import FolioCore

@Suite("BackupRestorer as a copy", TestTimeLimit.property)
struct RestoreCopyTests {
  private func backUp(_ desk: TestDesk, in folder: ArchiveFolder, source: AttachmentSource? = nil) async throws -> URL {
    try await BackupExporter(desk.workspace, appVersion: "1").export(to: folder.file("a.foliobackup"), source: source).url
  }

  /// Every id in the stored form of the pages that were made, taken from the records alone.
  private static func ids(in text: String) -> Set<String> {
    Set(text.matches(of: /[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}/).map { String($0.output) })
  }

  @Test func shouldPutEverythingInOneNewFolderUnderNewIDs() async throws {
    let sample = try await SampleWorkspace(try TestDesk())
    let folder = try ArchiveFolder()
    let url = try await backUp(sample.desk, in: folder)
    let other = try TestDesk(seed: 2)
    let existing = try await other.addPage("Here already")
    let copied = try await BackupRestorer(other.workspace).restoreAsCopy(from: url, folder: "From March")

    var leftOut = CopiedContent.LeftOut()
    (leftOut.versions, leftOut.conflicts, leftOut.trashed) = (1, 1, 1)
    #expect(copied.leftOut == leftOut && copied.pages == 4 && copied.missing.isEmpty && copied.templates.count == 1)
    let top = try #require(copied.roots.first)
    let bundle = try await other.workspace.read { try $0.bundle(of: [top]) }
    let made = try #require(bundle.pages[top]).page
    #expect(made.title == "From March" && made.variant == .folder && made.trashedAt == nil)
    #expect(try await other.workspace.read { try $0.pages(in: .workspace) }.map(\.id) == [existing, top])
    #expect(try await other.workspace.pages(titled: "Trashed").isEmpty)
    #expect(bundle.pages.count == 5)

    // Renaming the original with the ids of the copy gives the copy, so every reference followed.
    let text = try await other.workspace.storedText()
    let old = Self.ids(in: try await sample.desk.workspace.storedText())
    #expect(old.isDisjoint(with: Self.ids(in: text)))
    let project = try #require(bundle.pages(in: .page(top)).first)
    #expect(project.page.title == "Project" && project.page.favorite == nil)
    let tasks = try #require(bundle.pages(in: .page(project.page.id)).first { $0.page.title == "Tasks" })
    let row = try #require(bundle.rows(of: tasks.page.id).first)
    #expect(project.blocks.ordered.compactMap { project.blocks[$0]?.text.spans.first?.style.target } == [.page(row.page.id)])
    #expect(project.blocks.ordered.compactMap { project.blocks[$0]?.attributes.page } == [tasks.page.id])
    #expect(project.blocks.ordered.compactMap { project.blocks[$0]?.attributes.view } == tasks.database?.views.map(\.id))
    #expect(row.cells.values.contains(.relation([row.page.id])))
    #expect(Set(project.tags) == Set(bundle.tags.keys) && bundle.tags.values.map(\.name) == ["work"])

    let template = try #require(try await other.workspace.read { try $0.templates() }.first)
    #expect(template.id == copied.templates.first && template.recurrence?.isPaused == true && template.destination == project.page.id)
    let templatePage = try await other.blocks(of: template.root)
    #expect(templatePage.ordered.compactMap { templatePage[$0]?.text.spans.first?.style.target } == [.page(project.page.id)])

    guard case .image(let cover, _) = project.page.cover, case .image(let icon) = project.page.icon else {
      Issue.record("The pictures are gone")
      return
    }
    #expect(try await other.workspace.bytes(of: cover.blob) == Data("a picture".utf8))
    #expect(try await other.workspace.bytes(of: icon) == Data("an icon".utf8))
    #expect(project.blocks.ordered.compactMap { project.blocks[$0]?.attributes.file } == [cover] && template.icon == .image(icon))
    #expect(!sample.blobs.contains(cover.blob) && !sample.blobs.contains(icon))
    #expect(try await other.workspace.read { try $0.settings() } == SettingsRecord())
    try await FolioReconcilerTests.expectEqualToRebuild(other.workspace.store)
  }

  @Test func shouldCopyABackupBesideTheWorkspaceItCameFrom() async throws {
    let sample = try await SampleWorkspace(try TestDesk())
    let workspace = sample.desk.workspace
    let folder = try ArchiveFolder()
    let url = try await backUp(sample.desk, in: folder)
    let before = try await workspace.state().records
    // Into a page that is itself in the backup: the copy goes there and not into its own copy.
    let copied = try await BackupRestorer(workspace).restoreAsCopy(from: url, folder: "Copy", inside: sample.root)
    let top = try #require(copied.roots.first)
    #expect(try await workspace.read { try $0.page(top) }?.place.container == .page(sample.root))
    #expect(try await workspace.read { try $0.isLive(top) })
    let after = try await workspace.state().records
    #expect(Set(before).isSubset(of: after), "Nothing that was there changed")

    let pages = try await workspace.read { try $0.bundle(of: [top]) }
    #expect(pages.pages.count == 5)
    #expect(try await workspace.read { try $0.tags() }.map(\.name) == ["work"], "A tag of the same name is the same tag")
    #expect(pages.files.map(\.blob) == [sample.picture.blob], "The files are here already, so they are shared")
    let again = try await BackupRestorer(workspace).restoreAsCopy(from: url, folder: "Copy 2")
    #expect(again.pages == 4 && again.roots != copied.roots)
  }

  @Test func shouldGiveAnAttachmentANewIDWhenTheWorkspaceHoldsAnotherUnderIt() async throws {
    let sample = try await SampleWorkspace(try TestDesk())
    let folder = try ArchiveFolder()
    let url = try await backUp(sample.desk, in: folder)
    let other = try TestDesk(seed: 2)
    let blobs = try #require(other.workspace.blobs)
    try Data("something else".utf8).write(to: folder.file("other"))
    let staged = try await blobs.stage(contentsOf: folder.file("other"), as: sample.picture.blob)
    try await other.workspace.store.write { transaction in try staged.record(in: transaction.database) }
    let copied = try await BackupRestorer(other.workspace).restoreAsCopy(from: url, folder: "Copy")
    let file = try #require(try await other.workspace.read { try $0.bundle(of: copied.roots) }.files.first)
    #expect(file.blob != sample.picture.blob)
    #expect(try await other.workspace.bytes(of: file.blob) == Data("a picture".utf8))
    #expect(try await other.workspace.bytes(of: sample.picture.blob) == Data("something else".utf8))
  }

  @Test func shouldCopyInPartsJustAsItDoesInOne() async throws {
    var generator = SeededGenerator(seed: 5)
    for seed in UInt64(1)...4 {
      let desk = try TestDesk(seed: seed)
      _ = try await RandomWorkspace.grow(desk, using: &generator, steps: 50)
      let folder = try ArchiveFolder()
      let url = try await backUp(desk, in: folder)
      var shapes = [[String]]()
      for limit in [1, 7, 10_000] {
        let other = try TestDesk(seed: 50)
        let copied = try await ArchiveScratch.using(url, as: .backup, for: other.workspace) { reader, scratch in
          var copier = ContentCopier(reader, through: scratch, into: other.workspace, source: nil)
          copier.partRecords = limit
          return try await copier.copy(into: .workspace, folder: "Copy", { _ in })
        }
        let bundle = try await other.workspace.read { try $0.bundle(of: copied.roots) }
        #expect(bundle.pages.count == copied.pages + 1)
        #expect(copied.missing.isEmpty)
        #expect(copied.pages + copied.leftOut.trashed == (try await desk.workspace.read { try $0.all(PageRecord.self) }.count), "seed \(seed): no page is lost unseen")
        #expect(try await other.workspace.read { try $0.all(PageRecord.self) }.allSatisfy { $0.trashedAt == nil })
        shapes.append(Self.shape(bundle, of: copied.roots))
        try await FolioReconcilerTests.expectEqualToRebuild(other.workspace.store)
      }
      #expect(Set(shapes).count == 1, "seed \(seed)")
    }
  }

  /// The pages as an outline, without ids.
  static func shape(_ bundle: ContentBundle, of roots: [PageID]) -> [String] {
    var lines = [String]()
    func add(_ content: PageContent, _ depth: Int) {
      let tags = content.tags.compactMap { bundle.tags[$0]?.name }.sorted()
      let cells = content.cells.values.map { value in if case .files(let files) = value { "\(files.map(\.name))" } else { "" } }.sorted()
      let blocks = content.blocks.ordered.compactMap { content.blocks[$0] }.map { "\($0.text) \($0.isChecked) \($0.attributes.file?.name ?? "")" }
      lines.append("\(depth) \(content.page.title) \(content.page.variant) \(tags) \(cells) \(blocks) \(content.database?.properties.map(\.name) ?? [])")
      for child in bundle.pages(in: .page(content.page.id)) + bundle.pages(in: .database(content.page.id)) { add(child, depth + 1) }
    }
    for root in roots { if let content = bundle.pages[root] { add(content, 0) } }
    return lines
  }

  @Test func shouldBringPagesTheTreeCannotReach() async throws {
    let desk = try TestDesk()
    let (first, second) = (try await desk.addPage("First"), try await desk.addPage("Second"))
    let inside = try await desk.addPage("Inside", in: .page(second))
    let orphan = try await desk.addPage("Orphan")
    try await desk.workspace.write { moment, transaction in
      try PageRecord.edit(first, in: &transaction) { $0.place = PagePlace(.page(second), rank: .first) }
      try PageRecord.edit(second, in: &transaction) { $0.place = PagePlace(.page(first), rank: .first) }
      try PageRecord.edit(orphan, in: &transaction) { $0.place = PagePlace(.page(moment.newID()), rank: .first) }
    }
    let folder = try ArchiveFolder()
    let url = try await backUp(desk, in: folder)
    #expect(try await BackupReader.inspect(url).counts.pages == 4)
    let other = try TestDesk(seed: 2)
    let copied = try await BackupRestorer(other.workspace).restoreAsCopy(from: url, folder: "Copy")
    let bundle = try await other.workspace.read { try $0.bundle(of: copied.roots) }
    #expect(copied.pages == 4 && bundle.pages.count == 5)
    #expect(Set(bundle.pages(in: .page(try #require(copied.roots.first))).map(\.page.title)) == [first < second ? "First" : "Second", "Orphan"])
    _ = inside
  }

  @Test func shouldTakeBackWhatItWroteWhenItIsStopped() async throws {
    let desk = try TestDesk()
    for index in 0..<30 { try await desk.addPage("Page \(index)", [BlockBranch(Block(.paragraph, "words"))]) }
    let folder = try ArchiveFolder()
    let url = try await backUp(desk, in: folder)
    let other = try TestDesk(seed: 2)
    try await other.addPage("Here already")
    let before = try await other.workspace.state()
    let steps = Mutex(0)
    let task = Task {
      try await ArchiveScratch.using(url, as: .backup, for: other.workspace) { reader, scratch in
        var copier = ContentCopier(reader, through: scratch, into: other.workspace, source: nil)
        copier.partRecords = 10
        return try await copier.copy(into: .workspace, folder: "Copy") { _ in
          let step = steps.withLock { count in
            count += 1
            return count
          }
          if step == 3 { withUnsafeCurrentTask { $0?.cancel() } }
        }
      }
    }
    await expect(code: .backupCancelled) { _ = try await task.value }
    #expect(steps.withLock { $0 } == 3)
    #expect(try await other.workspace.state() == before)
  }

  /// The app ended in the middle: what is on disk at that moment is opened again.
  @Test func shouldCleanUpWhatTheEndOfTheProcessLeft() async throws {
    let desk = try TestDesk()
    let work = try await desk.workspace.write { moment, transaction in
      let tag = TagRecord(id: moment.newID(), name: "work")
      try tag.create(in: &transaction)
      return tag.id
    }
    for index in 0..<20 {
      let page = try await desk.addPage("Page \(index)", [BlockBranch(Block(.paragraph, "words"))])
      try await desk.workspace.write { moment, transaction in try PageTagRecord(page: page, tag: work, addedAt: moment.millis).put(in: &transaction) }
    }
    let template = try await desk.templates.create(.page, named: "Letter")
    let inside = try await desk.addPage("Enclosure", [BlockBranch(Block(.paragraph, "words"))], in: .page(template.root))
    let folder = try ArchiveFolder()
    let url = try await backUp(desk, in: folder)

    // Ids that no other test has: the clean-up leaves alone what any restore in this process is writing.
    let other = try TestDesk(seed: 62)
    let kept = try await other.addPage("Kept")
    try await PageWrites(other.workspace).trash([kept])
    let before = try await other.workspace.state()
    let directory = other.directory
    let copied = Mutex([URL]())
    // The templates' pages come last, so that the last copy taken holds them without their template.
    let finished = try await ArchiveScratch.using(url, as: .backup, for: other.workspace) { reader, scratch in
      var copier = ContentCopier(reader, through: scratch, into: other.workspace, source: nil)
      copier.partRecords = 1
      return try await copier.copy(into: .workspace, folder: "Copy") { step in
        guard [3, step.total - 1].contains(step.completed) else { return }
        let copy = folder.file("stopped \(step.completed)")
        if (try? FileManager.default.copyItem(at: directory, to: copy)) != nil { copied.withLock { $0.append(copy) } }
      }
    }
    #expect(copied.withLock { $0 }.count == 2)
    for (index, directory) in copied.withLock({ $0 }).enumerated() {
      let workspace = FolioWorkspace(try FolioStore.open(try #require(FolioVault(directory: directory))))
      let left = try await workspace.read { reads in try reads.all(PageRecord.self) }
      #expect(try await workspace.read { reads in try reads.pages(in: .workspace).allSatisfy { $0.trashedAt != nil } })
      #expect(left.contains { if case .template = $0.place.container { true } else { false } } == (index == 1))
      let report = await WorkspaceUpkeep(workspace, steps: [.copies]).run()
      #expect(report?.count(.copies) == left.count - 1)
      #expect(try await workspace.state() == before)
      #expect(await WorkspaceUpkeep(workspace, steps: [.copies]).run()?.count(.copies) == 0)
    }
    // What came to its end is no leftover.
    #expect(try await UnfinishedCopies(other.workspace).cleanUp() == 0)
    #expect(try await other.workspace.read { try $0.bundle(of: finished.roots) }.pages.count == 21)
    #expect(try await other.workspace.pages(titled: "Enclosure").count == 1)
    _ = inside
  }

  @Test func shouldLeaveAloneACopyThatIsStillRunningAndOneTheOwnerTookOut() async throws {
    let desk = try TestDesk()
    for index in 0..<20 { try await desk.addPage("Page \(index)") }
    let folder = try ArchiveFolder()
    let url = try await backUp(desk, in: folder)
    let other = try TestDesk(seed: 63)
    let directory = other.directory
    let stopped = folder.file("stopped")
    let copied = try await ArchiveScratch.using(url, as: .backup, for: other.workspace) { reader, scratch in
      var copier = ContentCopier(reader, through: scratch, into: other.workspace, source: nil)
      copier.partRecords = 1
      return try await copier.copy(into: .workspace, folder: "Copy") { step in
        if step.completed == 10 { try? FileManager.default.copyItem(at: directory, to: stopped) }
      }
    }
    let workspace = FolioWorkspace(try FolioStore.open(try #require(FolioVault(directory: stopped))))
    let half = try await workspace.read { reads in try reads.all(PageRecord.self) }
    try await UnfinishedCopies.begin(copied.roots.map(\.text))
    #expect(try await UnfinishedCopies(workspace).cleanUp() == 0)
    UnfinishedCopies.end(copied.roots.map(\.text))
    try await PageWrites(workspace).restore(copied.roots)
    #expect(try await UnfinishedCopies(workspace).cleanUp() == 0)
    #expect(try await workspace.read { reads in try reads.all(PageRecord.self) }.count == half.count)
  }

  @Test func shouldRefuseAPlaceThatIsGone() async throws {
    let sample = try await SampleWorkspace(try TestDesk())
    let folder = try ArchiveFolder()
    let url = try await backUp(sample.desk, in: folder)
    let restorer = BackupRestorer(sample.desk.workspace)
    await expect(code: .absent) { _ = try await restorer.restoreAsCopy(from: url, folder: "Copy", inside: PageID(UUID.v7())) }
    await expect(code: .absent) { _ = try await restorer.restoreAsCopy(from: url, folder: "Copy", inside: sample.trashed) }
  }

  @Test func shouldMatchTagsByNameAndFollowThemIntoFilters() async throws {
    let desk = try TestDesk()
    let database = try await desk.addPage("Tasks", variant: .database)
    let tags = try await desk.workspace.write { moment, transaction in
      let tags = ["Home ", "work", "Unused"].map { TagRecord(id: moment.newID(), name: $0, color: .red) }
      for tag in tags { try tag.create(in: &transaction) }
      let filter = FilterNode.any([.all([.condition(FilterCondition(.tags, .contains, .tags([tags[0].id, tags[1].id])))])])
      try ViewRecord(id: moment.newID(), database: database, name: "Tagged", layout: .list, filter: filter, rank: .first).create(in: &transaction)
      return tags
    }
    let folder = try ArchiveFolder()
    let url = try await backUp(desk, in: folder)
    let other = try TestDesk(seed: 2)
    let home: TagID = try await other.workspace.write { moment, transaction in
      let tag = TagRecord(id: moment.newID(), name: "hóme", color: .blue)
      try tag.create(in: &transaction)
      return tag.id
    }
    let copied = try await BackupRestorer(other.workspace).restoreAsCopy(from: url, folder: "Copy")
    let known = try await other.workspace.read { try $0.tags() }
    #expect(known.map(\.name).sorted() == ["hóme", "work"], "Names are compared as they are when the owner types one")
    #expect(copied.tags.count == 1)
    let work = try #require(known.first { $0.name == "work" })
    #expect(work.color == .red && !tags.map(\.id).contains(work.id))
    let views = try await other.workspace.read { try $0.bundle(of: copied.roots) }.pages.values.compactMap(\.database).flatMap(\.views)
    #expect(views.compactMap(\.filter) == [.any([.all([.condition(FilterCondition(.tags, .contains, .tags([home, work.id])))])])])
  }

  @Test func shouldCopyAnEmptyWorkspaceAsAnEmptyFolder() async throws {
    let folder = try ArchiveFolder()
    let url = try await backUp(try TestDesk(), in: folder)
    let other = try TestDesk(seed: 2)
    let copied = try await BackupRestorer(other.workspace).restoreAsCopy(from: url, folder: "Copy")
    #expect(copied.pages == 0 && copied.roots.count == 1)
    #expect(try await other.workspace.pages(titled: "Copy").count == 1)
  }
}
