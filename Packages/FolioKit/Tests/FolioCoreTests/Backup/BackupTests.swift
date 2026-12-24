import Foundation
import ShadowCore
import ShadowStore
import ShadowSync
import ShadowTestSupport
import Synchronization
import Testing

@testable import FolioCore

@Suite("Backup", TestTimeLimit.property)
struct BackupTests {
  private func exporter(_ desk: TestDesk) -> BackupExporter { BackupExporter(desk.workspace, appVersion: "1.2") }

  @Test func shouldRestoreEverythingUnderTheSameIDs() async throws {
    let sample = try await SampleWorkspace(try TestDesk())
    let folder = try ArchiveFolder()
    let result = try await exporter(sample.desk).export(to: folder.file("a.foliobackup"))
    #expect(result.bytes == AttachmentFinder.size(result.url))
    #expect(folder.names == ["a.foliobackup"])

    let summary = try await BackupReader.inspect(result.url)
    #expect(summary == result.summary)
    #expect(summary.workspaceName == "Notes" && summary.appVersion == "1.2" && summary.created == sample.desk.now)
    var counts = BackupCounts()
    (counts.pages, counts.databases, counts.rows, counts.trashed, counts.blocks) = (2, 1, 1, 1, 4)
    (counts.templates, counts.tags, counts.versions, counts.conflicts) = (1, 1, 1, 1)
    #expect(summary.counts == counts)
    #expect(summary.files == 3 && summary.missing.isEmpty && summary.listed == 0 && summary.newerChanges == 0)

    let other = try TestDesk(seed: 2)
    let restorer = BackupRestorer(other.workspace)
    #expect(try await restorer.isEmpty())
    let restored = try await restorer.restoreExactly(from: result.url)
    #expect(restored.missing.isEmpty)
    #expect(try await other.workspace.state() == sample.desk.workspace.state())
    for blob in sample.blobs { #expect(try await other.workspace.bytes(of: blob) == sample.desk.workspace.bytes(of: blob)) }
    try await FolioReconcilerTests.expectEqualToRebuild(other.workspace.store)
  }

  @Test func shouldRestoreAnyWorkspaceAsItWas() async throws {
    for seed in UInt64(1)...6 {
      var generator = SeededGenerator(seed: seed)
      let desk = try TestDesk(seed: seed)
      _ = try await RandomWorkspace.grow(desk, using: &generator, steps: 60)
      // A restore counts the days of the trash anew.
      try await desk.workspace.write { moment, transaction in
        for page in try IndexReads(transaction).all(PageRecord.self) where page.trashedAt != nil {
          try PageRecord.edit(page.id, in: &transaction) { $0.trashedAt = moment.millis }
        }
      }
      let folder = try ArchiveFolder()
      let result = try await exporter(desk).export(to: folder.file("a.foliobackup"))
      let other = try TestDesk(seed: seed + 100, start: desk.now)
      let restored = try await BackupRestorer(other.workspace).restoreExactly(from: result.url)
      #expect(restored.missing.isEmpty, "seed \(seed)")
      #expect(try await other.workspace.state() == desk.workspace.state(), "seed \(seed)")
      let reader = try ArchiveReader(result.url, as: .backup)
      for file in reader.manifest.files { #expect(try await other.workspace.bytes(of: file.blob) == desk.workspace.bytes(of: file.blob)) }

      // A second backup of what was restored holds the same records and files.
      let again = try await exporter(other).export(to: folder.file("b.foliobackup"))
      #expect(again.summary.counts == result.summary.counts, "seed \(seed)")
      #expect(try ArchiveReader(again.url, as: .backup).manifest.parts == reader.manifest.parts, "seed \(seed)")
    }
  }

  @Test func shouldSyncAfterARestore() async throws {
    let sample = try await SampleWorkspace(try TestDesk())
    let folder = try ArchiveFolder()
    let result = try await exporter(sample.desk).export(to: folder.file("a.foliobackup"))
    let restored = try TestDesk(seed: 2, start: sample.desk.now.addingTimeInterval(-3600))
    _ = try await BackupRestorer(restored.workspace).restoreExactly(from: result.url)
    let phone = try TestDesk(seed: 3)
    try await restored.exchange(with: phone)
    #expect(try await phone.workspace.state() == restored.workspace.state())

    try await phone.workspace.write { _, transaction in try PageRecord.edit(sample.root, in: &transaction) { $0.title = "On the phone" } }
    try await restored.edit(sample.root) { tree in tree.insert([BlockBranch(Block(.paragraph, "on the desk"))], at: BlockPosition(parent: nil, index: 0)) }
    try await restored.exchange(with: phone)
    #expect(try await restored.workspace.state() == phone.workspace.state())
    #expect(try await restored.workspace.read { try $0.page(sample.root) }?.title == "On the phone")
    #expect(try await phone.blocks(of: sample.root).ordered.count == 4)
  }

  @Test func shouldLetNewerWorkOfOtherDevicesWinOverARestoredBackup() async throws {
    let desk = try TestDesk()
    let (page, folder) = (try await desk.addPage("Plan", [BlockBranch(Block(.paragraph, "old words"))]), try await desk.addPage("Folder", variant: .folder))
    let line = try #require(try await desk.blocks(of: page).roots.first)
    let archives = try ArchiveFolder()
    let result = try await exporter(desk).export(to: archives.file("a.foliobackup"))
    let phone = try TestDesk(seed: 2, start: desk.now + 5 * 86_400)
    try await desk.send(to: phone)
    try await phone.workspace.write { _, transaction in
      try PageRecord.edit(page, in: &transaction) { page in
        page.title = "The new plan"
        page.place = PagePlace(.page(folder), rank: .first)
      }
    }
    try await phone.edit(page) { tree in
      tree.update(line) { block in
        block.text = "new words"
        block.type = .known(.heading1)
      }
    }
    // The first device is lost, and its backup comes back on another one days after the phone was last used.
    let restored = try TestDesk(seed: 3, start: desk.now + 11 * 86_400)
    _ = try await BackupRestorer(restored.workspace).restoreExactly(from: result.url)
    try await phone.send(to: restored)
    try await restored.send(to: phone)
    for device in [phone, restored] {
      let record = try #require(try await device.workspace.read { try $0.page(page) })
      #expect(record.title == "The new plan" && record.place.container == .page(folder))
      let block = try #require(try await device.blocks(of: page)[line])
      #expect(block.text.plain == "new words" && block.type == .known(.heading1))
    }
    try await restored.workspace.write { _, transaction in try PageRecord.edit(page, in: &transaction) { $0.title = "Later still" } }
    try await restored.send(to: phone)
    #expect(try await phone.workspace.read { try $0.page(page) }?.title == "Later still")
  }

  @Test func shouldGiveARestoredTrashAllItsDaysAgain() async throws {
    let desk = try TestDesk()
    let page = try await desk.addPage("Wanted back")
    let template = try await desk.templates.create(.page, named: "Notes")
    try await PageWrites(desk.workspace).trash([page])
    try await desk.templates.delete(template.id)
    let folder = try ArchiveFolder()
    let result = try await exporter(desk).export(to: folder.file("a.foliobackup"))
    let other = try TestDesk(seed: 2, start: desk.now + 60 * 86_400)
    _ = try await BackupRestorer(other.workspace).restoreExactly(from: result.url)
    func expire() async throws -> [Int] {
      [try await PageWrites(other.workspace).expireTrash(by: .trusted).pages, try await other.templates.purgeExpired(by: .trusted)]
    }
    #expect(try await expire() == [0, 0])
    other.advance(by: 29 * 86_400)
    #expect(try await expire() == [0, 0])
    #expect(try await other.workspace.read { try TrashList.load(in: $0) }.items.map(\.id) == [page])
    other.advance(by: 86_400)
    #expect(try await expire() == [1, 1])
  }

  @Test func shouldRefuseToRestoreOverAnything() async throws {
    let sample = try await SampleWorkspace(try TestDesk())
    let folder = try ArchiveFolder()
    let result = try await exporter(sample.desk).export(to: folder.file("a.foliobackup"))
    let other = try TestDesk(seed: 2)
    let page = try await other.addPage("Here already")
    let before = try await other.workspace.state()
    await expect(code: .backupNotEmpty) { _ = try await BackupRestorer(other.workspace).restoreExactly(from: result.url) }
    try await other.workspace.write { _, transaction in try PageRecord.purge(page.ref, in: &transaction) }
    #expect(try await !BackupRestorer(other.workspace).isEmpty(), "Something was here, so another device may still hold it")
    #expect(before != WorkspaceState(index: [:], records: []))
  }

  @Test func shouldNameWhatIsMissingAndAskForItElsewhere() async throws {
    let desk = try TestDesk()
    let sample = try await SampleWorkspace(desk)
    // Another device has the records but none of the files.
    let phone = try TestDesk(seed: 2)
    try await desk.send(to: phone)
    let folder = try ArchiveFolder()
    let without = try await exporter(phone).export(to: folder.file("without.foliobackup"))
    #expect(without.summary.files == 0)
    #expect(
      Set(without.summary.missing) == [
        MissingAttachment(id: sample.picture.blob, name: "Picture.png"), MissingAttachment(id: sample.icon, name: ""),
        MissingAttachment(id: sample.versionBody, name: ""),
      ])

    let asked = Mutex<[BlobID]>([])
    let source: AttachmentSource = { blob in
      asked.withLock { $0.append(blob) }
      return blob == sample.icon ? nil : try await desk.workspace.localURL(of: blob)
    }
    let with = try await exporter(phone).export(to: folder.file("with.foliobackup"), source: source)
    #expect(asked.withLock { $0 } == sample.blobs.sorted())
    #expect(with.summary.files == 2 && with.summary.missing.map(\.id) == [sample.icon])

    let restored = try TestDesk(seed: 3)
    let outcome = try await BackupRestorer(restored.workspace).restoreExactly(from: with.url)
    #expect(outcome.missing.map(\.id) == [sample.icon])
    #expect(try await restored.workspace.bytes(of: sample.picture.blob) == Data("a picture".utf8))
    #expect(try await restored.workspace.read { try $0.page(sample.root) }?.icon == .image(sample.icon))
  }

  @Test func shouldStopAskingASourceThatKeepsFailing() async throws {
    let desk = try TestDesk()
    var blobs = [FileReference]()
    for index in 0..<8 { blobs.append(try await desk.workspace.addFile(Data("\(index)".utf8), name: "\(index)", type: "public.data")) }
    let files = blobs
    try await desk.addPage(
      "Files",
      files.map { file in
        var attributes = BlockAttributes()
        attributes.file = file
        return BlockBranch(Block(.file, attributes: attributes))
      })
    let phone = try TestDesk(seed: 2)
    try await desk.send(to: phone)
    let asked = Mutex(0)
    let folder = try ArchiveFolder()
    let result = try await exporter(phone).export(
      to: folder.file("a.foliobackup"),
      source: { _ in
        asked.withLock { $0 += 1 }
        throw URLError(.notConnectedToInternet)
      })
    #expect(asked.withLock { $0 } == 3)
    #expect(result.summary.missing.count == 8)
  }

  @Test func shouldLeaveOutAnAttachmentNothingNames() async throws {
    let desk = try TestDesk()
    let sample = try await SampleWorkspace(desk)
    let unnamed = try await desk.workspace.addFile(Data("unnamed".utf8), name: "unnamed", type: "public.data").blob
    let folder = try ArchiveFolder()
    let result = try await exporter(desk).export(to: folder.file("a.foliobackup"))
    let zip = try ZipArchive(contentsOf: result.url, maximumBytes: .max, maximumEntries: .max)
    #expect(zip.entries[ArchiveManifest.fileName(of: unnamed)] == nil)
    #expect(sample.blobs.allSatisfy { zip.entries[ArchiveManifest.fileName(of: $0)] != nil })
  }

  @Test func shouldKeepAnAttachmentNamedInAWayThisBuildDoesNotKnow() async throws {
    let desk = try TestDesk()
    let page = try await desk.addPage("Page")
    let blob = try await desk.workspace.addFile(Data("later".utf8), name: "later", type: "public.data").blob
    try await desk.edit(page) { tree in
      var attributes = BlockAttributes()
      attributes.members["scan"] = ["pages": [.string(blob.description)]]
      tree.insert([BlockBranch(Block(.paragraph, "x", attributes: attributes))], at: BlockPosition(parent: nil, index: 0))
    }
    let folder = try ArchiveFolder()
    let result = try await exporter(desk).export(to: folder.file("a.foliobackup"))
    #expect(result.summary.files == 1 && result.summary.missing.isEmpty)
    let other = try TestDesk(seed: 2)
    _ = try await BackupRestorer(other.workspace).restoreExactly(from: result.url)
    #expect(try await other.workspace.bytes(of: blob) == Data("later".utf8))

    let third = try TestDesk(seed: 3)
    let copied = try await BackupRestorer(third.workspace).restoreAsCopy(from: result.url, folder: "Copy")
    let bundle = try await third.workspace.read { try $0.bundle(of: copied.roots) }
    let scans = bundle.pages.values.flatMap { page in page.blocks.ordered.compactMap { page.blocks[$0]?.attributes.members["scan"]?["pages"]?.arrayValue?.first } }
    let copy = try #require(scans.first?.stringValue.flatMap { BlobID($0) })
    #expect(copy != blob)
    #expect(try await third.workspace.bytes(of: copy) == Data("later".utf8))
  }

  @Test func shouldSayHowManyNewerChangesItCouldNotTake() async throws {
    let desk = try TestDesk()
    try await desk.workspace.write { moment, transaction in try TagRecord(id: moment.newID(), name: "tag").create(in: &transaction) }
    let line = try #require(try await desk.workspace.store.pendingChanges(limit: .max).first).line
    let newer = Data(String(decoding: line, as: UTF8.self).replacing(#""fo_tag""#, with: #""fo_from_later""#).replacing(#""schema":1"#, with: #""schema":9"#).utf8)
    let phone = try TestDesk(seed: 2)
    _ = try await phone.workspace.store.applyRemote([line, newer])
    let folder = try ArchiveFolder()
    let result = try await exporter(phone).export(to: folder.file("a.foliobackup"))
    #expect(result.summary.newerChanges == 1 && result.summary.counts.tags == 1)
  }

  @Test func shouldKeepAValueAsDeepAsTheStoreTakes() async throws {
    let desk = try TestDesk()
    let page = try await desk.addPage("Page")
    let deep = (0..<61).reduce(JSONValue.string("deep")) { value, _ in .array([value]) }
    try await desk.edit(page) { tree in
      var attributes = BlockAttributes()
      attributes.members["later"] = deep
      tree.insert([BlockBranch(Block(.paragraph, "x", attributes: attributes))], at: BlockPosition(parent: nil, index: 0))
    }
    let phone = try TestDesk(seed: 2)
    try await desk.send(to: phone)
    #expect(try await phone.workspace.state() == desk.workspace.state(), "It is no deeper than what syncs")
    let folder = try ArchiveFolder()
    let result = try await exporter(desk).export(to: folder.file("a.foliobackup"))
    let other = try TestDesk(seed: 3)
    _ = try await BackupRestorer(other.workspace).restoreExactly(from: result.url)
    #expect(try await other.workspace.state() == desk.workspace.state())
  }

  @Test func shouldLeaveNothingBehindWhenStoppedAndKeepTheFileThatWasThere() async throws {
    let sample = try await SampleWorkspace(try TestDesk())
    let folder = try ArchiveFolder()
    let url = folder.file("a.foliobackup")
    try Data("before".utf8).write(to: url)
    let exporter = exporter(sample.desk)
    let task = Task { try await exporter.export(to: url, progress: { progress in if progress.stage == .files { withUnsafeCurrentTask { $0?.cancel() } } }) }
    await expect(code: .backupCancelled) { _ = try await task.value }
    #expect(folder.names == ["a.foliobackup"])
    #expect(try Data(contentsOf: url) == Data("before".utf8))
    _ = try await exporter.export(to: url)
    #expect(try await BackupReader.inspect(url).files == 3)
  }

  @Test func shouldRefuseWhatAnArchiveCannotHold() async throws {
    let sample = try await SampleWorkspace(try TestDesk())
    let folder = try ArchiveFolder()
    let small = BackupExporter(sample.desk.workspace, appVersion: "1", limits: ZipLimits(entries: 100, bytes: 20))
    await expect(code: .backupTooLarge) { _ = try await small.export(to: folder.file("a.foliobackup")) }
    await expect(code: .backupFile) { _ = try await small.export(to: folder.file("nowhere/a.foliobackup")) }
    #expect(folder.names.isEmpty)
  }

  @Test func shouldSplitManyRecordsIntoParts() async throws {
    let desk = try TestDesk()
    let text = String(repeating: "words ", count: 2_000)
    let branches = (0..<400).map { BlockBranch(Block(.paragraph, RichText("\($0) \(text)"))) }
    try await desk.addPage("Long", branches)
    let folder = try ArchiveFolder()
    let result = try await exporter(desk).export(to: folder.file("a.foliobackup"))
    let parts = try ArchiveReader(result.url, as: .backup).manifest.parts
    #expect(parts.filter { $0.kind == .block }.count == 2)
    #expect(parts.allSatisfy { $0.bytes <= ArchiveBuilder.partBytes + 1024 })
    #expect(parts.map(\.name) == (1...parts.count).map(ArchiveManifest.partName))
    let other = try TestDesk(seed: 2)
    _ = try await BackupRestorer(other.workspace).restoreExactly(from: result.url)
    #expect(try await other.workspace.state() == desk.workspace.state())
  }

  @Test func shouldReportEachStageToItsEnd() async throws {
    let sample = try await SampleWorkspace(try TestDesk())
    let folder = try ArchiveFolder()
    let seen = Mutex<[BackupProgress]>([])
    let note: BackupProgressHandler = { progress in seen.withLock { $0.append(progress) } }
    let result = try await exporter(sample.desk).export(to: folder.file("a.foliobackup"), progress: note)
    #expect(seen.withLock { $0 }.filter { $0.fraction == 1 }.map(\.stage) == [.records, .files])
    seen.withLock { $0 = [] }
    let other = try TestDesk(seed: 2)
    _ = try await BackupRestorer(other.workspace).restoreExactly(from: result.url, progress: note)
    #expect(seen.withLock { $0 }.filter { $0.fraction == 1 }.map(\.stage) == [.records, .files])
  }

  @Test func shouldOfferAFileNameWithTheDay() throws {
    let day = try #require(CivilDate("2026-03-09"))
    #expect(BackupExporter.fileName(for: "Work/Home", on: day) == "Work-Home 2026-03-09.foliobackup")
    #expect(BackupExporter.fileName(for: "", on: day) == "Shadow Folio 2026-03-09.foliobackup")
    #expect(BackupExporter.fileName(for: String(repeating: "é", count: 300), on: day).utf8.count <= ArchiveName.maximumBytes)
  }
}

/// Expects a failure of the core with one code.
func expect(code: FolioError.Code, sourceLocation: SourceLocation = #_sourceLocation, _ body: () async throws -> Void) async {
  do {
    try await body()
    Issue.record("Nothing was thrown, not \(code.rawValue)", sourceLocation: sourceLocation)
  } catch {
    #expect((error as? FolioError)?.reason == code, "\(error)", sourceLocation: sourceLocation)
  }
}
