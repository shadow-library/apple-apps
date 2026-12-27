import Foundation
import ShadowCore
import ShadowStore
import ShadowTestSupport
import Synchronization
import Testing

@testable import FolioCore

@Suite("Import writer", TestTimeLimit.standard)
struct ImportWriterTests {
  /// Folders of notes that name one another.
  private static func notes(_ count: Int) -> [String: String] {
    Dictionary(
      uniqueKeysWithValues: (0..<count).map { number in
        ("Part \(number / 10)/Note \(number).md", "---\ntags: [note, part \(number / 10)]\n---\n# Note \(number)\n\nOne\n\nTo [[Note \((number * 7 + 3) % count)]].\n\n- a\n- b\n")
      })
  }

  /// Every page there is, in the trash or not.
  private static func pages(_ desk: TestDesk) async throws -> [PageRecord] { try await desk.workspace.read { reads in try reads.all(PageRecord.self) } }

  // Where it goes.

  @Test func shouldPutPagesIntoAnyContainer() async throws {
    let desk = try ImportDesk()
    let root = try desk.place(["A.md": "a", "Folder/B.md": "b", "Folder/In/C.md": "c", "Empty/.keep": "", "T.csv": "Name,N\nx,1\n"], in: "Files")
    let plan = try await desk.importer.plan([root])
    #expect(plan.suggestedTitle == "Files")
    let first = try await desk.desk.addPage("First")

    // Under a new folder at the end of the workspace.
    let wrapped = try await desk.content(of: try await desk.importer.apply(plan, folder: "  From\nelsewhere "), plan)
    #expect(wrapped.outline == ["/From elsewhere", "  A", "  /Empty", "  /Folder", "    B", "    /In", "      C", "  #T", "    -x"])
    let top = try await desk.desk.workspace.read { reads in try reads.pages(in: .workspace) }
    #expect(top.map(\.id) == [first] + wrapped.outcome.roots)

    // A folder holds folders. A page does not, so they become pages that lead to what is in them.
    let folder = try await desk.desk.addPage("Folder", variant: .folder)
    let inFolder = try await desk.content(of: try await desk.importer.apply(plan, into: .page(folder)), plan)
    #expect(inFolder.outline == ["A", "/Empty", "/Folder", "  B", "  /In", "    C", "#T", "  -x"])
    let wrappedInFolder = try await desk.content(of: try await desk.importer.apply(plan, into: .page(folder), folder: "All"), plan)
    #expect(wrappedInFolder.outline == ["/All", "  A", "  /Empty", "  /Folder", "    B", "    /In", "      C", "  #T", "    -x"])
    #expect(try wrappedInFolder.page("All").page.place.container == .page(folder))
    let inPage = try await desk.content(of: try await desk.importer.apply(plan, into: .page(first), folder: "All"), plan)
    #expect(inPage.outline == ["All", "  A", "  Empty", "  Folder", "    B", "    In", "      C", "  #T", "    -x"])
    #expect(inPage.lines(try inPage.page("Folder")) == ["pageLink -> B", "pageLink -> In"].map { $0.replacing("pageLink", with: BlockType.pageLink.rawValue) })
    #expect(try inPage.page("All").page.place.container == .page(first))
  }

  @Test func shouldMakeRowsInADatabase() async throws {
    let desk = try ImportDesk()
    let database = try await desk.desk.addPage("Notes", variant: .database)
    let plan = try await desk.importer.plan([try desk.place(["A.md": "a", "Folder/B.md": "b"], in: "Files")])
    // However the caller names it.
    let found = try await desk.content(of: try await desk.importer.apply(plan, into: .page(database)), plan)
    #expect(found.outline == ["-A", "-Folder", "  B"])
    // A database is no row.
    let table = try await desk.importer.plan([try desk.place(["T.csv": "Name,N\nx,1\n"], in: "Table")])
    await #expect(performing: { try await desk.importer.apply(table, into: .database(database)) }, throws: { ($0 as? FolioError)?.reason == .rowVariant })
    let held = try await desk.content(of: try await desk.importer.apply(table, into: .database(database), folder: "Tables"), table)
    #expect(held.outline == ["-Tables", "  #T", "    -x"])
  }

  @Test func shouldRefuseAPlaceThatIsGone() async throws {
    let desk = try ImportDesk()
    let plan = try await desk.importer.plan([try desk.place(["A.md": "a"], in: "Files")])
    let page = try await desk.desk.addPage("Page")
    try await PageWrites(desk.desk.workspace).trash([page])
    await #expect(performing: { try await desk.importer.apply(plan, into: .page(page)) }, throws: { ($0 as? FolioError)?.reason == .targetInTrash })
    await #expect(performing: { try await desk.importer.apply(plan, into: .page(PageID(UUID()))) }, throws: { ($0 as? FolioError)?.reason == .targetAbsent })
    #expect(try await Self.pages(desk.desk).count == 1)
  }

  @Test func shouldBringNothingFromNothing() async throws {
    let desk = try ImportDesk()
    let plan = try await desk.importer.plan([try desk.place([".hidden/A.md": "a", "style.css": "x"], in: "Files")])
    #expect(plan.isEmpty)
    #expect(plan.warnings.count == 2)
    #expect(try await desk.importer.apply(plan, folder: "None").roots.isEmpty)
    #expect(try await Self.pages(desk.desk).isEmpty)
  }

  // Tags.

  @Test func shouldUseTheTagsThereAre() async throws {
    let desk = try ImportDesk()
    let page = try await desk.desk.addPage("Page")
    let writes = TagWrites(desk.desk.workspace)
    for name in ["Harbour", "Tide"] { try await writes.add(writes.create(name), to: [page]) }
    let known = try await desk.desk.workspace.read { reads in try reads.tags() }
    let found = try await desk.bring(try desk.place(["A.md": "---\ntags: [zebra, harbour, TIDE, apple]\n---\na"], in: "Files"))
    #expect(found.tags[try found.page("A").page.id] == ["zebra", "Harbour", "Tide", "apple"])
    let all = try await desk.desk.workspace.read { reads in try reads.tags() }
    #expect(all.count == 4)
    #expect(known.allSatisfy(all.contains))
  }

  // Stops.

  @Test func shouldShowAllOrNothing() async throws {
    var desk = try ImportDesk()
    desk.importer.partRecords = 40
    let plan = try await desk.importer.plan([try desk.place(Self.notes(60), in: "Notes")])
    let workspace = desk.desk.workspace
    let seen = Task {
      var counts = Set<Int>()
      while let count = try? await workspace.read({ reads in try reads.pages(in: .workspace).count { $0.trashedAt == nil } }) {
        counts.insert(count)
        await Task.yield()
      }
      return counts
    }
    let steps = Mutex([ImportProgress]())
    let found = try await desk.content(of: try await desk.importer.apply(plan, progress: { step in steps.withLock { $0.append(step) } }), plan)
    seen.cancel()
    let counts = await seen.value
    #expect(counts.isSubset(of: [0, 6]))
    #expect(found.outline.count == 66)
    #expect(found.bundle.pages.values.allSatisfy { $0.page.trashedAt == nil })
    let told = steps.withLock { $0 }
    #expect(told.count > 5)
    #expect(told.map(\.completed) == told.map(\.completed).sorted())
    #expect(told.last == ImportProgress(.pages, 66, of: 66))
    #expect(try await desk.importer.cleanUp() == 0)
  }

  @Test func shouldLeaveNothingWhenStopped() async throws {
    var desk = try ImportDesk()
    desk.importer.partRecords = 40
    let importer = desk.importer
    let root = try desk.place(Self.notes(60), in: "Notes")
    let plan = try await importer.plan([root])
    for stop in [0, 1, 30] {
      let task = Mutex<Task<ImportOutcome, any Error>?>(nil)
      let gate = AsyncStream<Void>.makeStream()
      let work = Task {
        for await _ in gate.stream { break }
        return try await importer.apply(plan) { step in if step.completed >= stop { task.withLock { $0?.cancel() } } }
      }
      task.withLock { $0 = work }
      gate.continuation.yield()
      await #expect(performing: { _ = try await work.value }, throws: { ($0 as? FolioError)?.reason == .importCancelled })
      #expect(try await Self.pages(desk.desk).isEmpty)
      #expect(try await desk.desk.workspace.read { reads in try reads.all(BlockRecord.self).isEmpty && reads.tags().isEmpty })
    }
    // The same plan can still be brought in.
    #expect(try await desk.importer.apply(plan).counts.pages == 60)
    #expect(try await desk.desk.workspace.read { reads in try reads.pages(in: .workspace).count } == 6)
    let reading = Task { try await importer.plan([root]) }
    reading.cancel()
    await #expect(performing: { _ = try await reading.value }, throws: { ($0 as? FolioError)?.reason == .importCancelled })
  }

  /// The app ended in the middle: what is on disk at that moment is opened again.
  @Test func shouldCleanUpAfterACrash() async throws {
    var desk = try ImportDesk()
    desk.importer.partRecords = 40
    let kept = try await desk.desk.addPage("Kept")
    try await PageWrites(desk.desk.workspace).trash([kept])
    let plan = try await desk.importer.plan([try desk.place(Self.notes(60), in: "Notes")])
    let copy = desk.folder.url.appending(path: "copy", directoryHint: .isDirectory)
    let directory = desk.desk.directory
    let isCopied = Mutex(false)
    try await desk.importer.apply(plan) { step in
      guard step.stage == .pages, step.completed > 20 else { return }
      isCopied.withLock { isCopied in
        if !isCopied { isCopied = (try? FileManager.default.copyItem(at: directory, to: copy)) != nil }
      }
    }
    let vault = try #require(FolioVault(directory: copy))
    let workspace = FolioWorkspace(try FolioStore.open(vault))
    let left = try await workspace.read { reads in try reads.all(PageRecord.self) }
    #expect(left.count > 20)
    #expect(try await workspace.read { reads in try reads.pages(in: .workspace).allSatisfy { $0.trashedAt != nil } })
    let upkeep = WorkspaceUpkeep(workspace, steps: [.imports])
    _ = await upkeep.run()
    #expect(try await workspace.read { reads in try reads.all(PageRecord.self).map(\.id) } == [kept])
    #expect(try await workspace.read { reads in try reads.all(BlockRecord.self).isEmpty })
    #expect(try await Importer(workspace).cleanUp() == 0)
    // What came to its end is no leftover.
    #expect(try await desk.importer.cleanUp() == 0)
    #expect(try await Self.pages(desk.desk).count == 67)
  }

  // Attachments.

  /// Its pages stand in the trash meanwhile, which the owner can empty.
  @Test func shouldLeaveNothingWhenTheTrashIsEmptiedMeanwhile() async throws {
    var desk = try ImportDesk()
    desk.importer.partRecords = 40
    let root = try desk.place(Self.notes(40), in: "Notes")
    let (importer, workspace) = (desk.importer, desk.desk.workspace)
    let plan = try await importer.plan([root])
    await expect(code: .absent) {
      _ = try await importer.apply(plan, folder: "Notes") { step in
        guard step.stage == .pages, step.completed > 10, step.completed < 20 else { return }
        let emptied = DispatchSemaphore(value: 0)
        Task.detached {
          _ = try? await PageWrites(workspace).emptyTrash()
          emptied.signal()
        }
        emptied.wait()
      }
    }
    #expect(try await Self.pages(desk.desk).isEmpty)
  }

  /// A page cannot hold a folder, which becomes a page there with all that a newer version says of it.
  @Test func shouldKeepWhatItDoesNotKnowOfAFolderMadeAPage() async throws {
    let desk = try TestDesk()
    let folder = try await desk.addPage("Folder", variant: .folder)
    try await desk.addPage("Inside", in: .page(folder))
    try await desk.workspace.store.write { transaction in _ = try transaction.set(folder.ref, ["icon": ["shape": "star"], "cover": ["film": "a"]]) }
    let bundle = try await desk.workspace.read { reads in try reads.bundle(of: [folder]) }
    let page = try #require(bundle.settlingFolders(allowed: false, desk.workspace.moment()).pages[folder]?.page)
    #expect(page.variant == .page && page.keptIcon.stored == ["shape": "star"] && page.keptCover.stored == ["film": "a"])
  }

  @Test func shouldStopWhenTheFilesAreGone() async throws {
    let desk = try ImportDesk()
    let folder = try desk.place(["A.md": "a ![](one.png) ![](two.png)", "one.png": "1", "two.png": "2"], in: "Files")
    let archive = try desk.zip(["A.md": "a ![](one.png)", "one.png": "1"], as: "Files.zip")
    let plan = try await desk.importer.plan([folder])
    #expect(plan.counts.attachments == 2)
    try FileManager.default.removeItem(at: folder.appending(path: "two.png"))
    await #expect(performing: { try await desk.importer.apply(plan) }, throws: { ($0 as? FolioError)?.reason == .importOutdated })
    let packed = try await desk.importer.plan([archive])
    try FileManager.default.removeItem(at: archive)
    // The plan holds the archive it has read open, so it may still be able to bring it in; if not, it says so and leaves nothing.
    do { try await desk.importer.apply(packed) } catch { #expect(error.reason == .importOutdated) }
    #expect(try await Self.pages(desk.desk).count <= 1)
  }

  @Test func shouldKeepAFileOnceForAllItsPages() async throws {
    let desk = try ImportDesk()
    let found = try await desk.bring(
      try desk.place(["A.md": "a ![one](x/one.png) ![two](two.png)", "x/one.png": "first", "two.png": "second", "B.md": "b ![](two.png)"], in: "Files"))
    let files = found.bundle.pages.values.flatMap(\.fileNames)
    #expect(files.map(\.name).sorted() == ["one.png", "two.png", "two.png"])
    #expect(Set(files.map(\.blob)).count == 2)
    #expect(try await found.content(of: try found.page("B").blocks.branches.last?.block.attributes.file) == Data("second".utf8))
  }

  // Other devices.

  @Test func shouldReachAnotherDevice() async throws {
    var desk = try ImportDesk()
    desk.importer.partRecords = 50
    let other = try TestDesk(seed: 9)
    let home = try await other.addPage("Home")
    let plan = try await desk.importer.plan([ImportDesk.fixture("vault")])
    let outcome = try await desk.importer.apply(plan)
    let here = try await desk.content(of: outcome, plan)
    try await desk.desk.exchange(with: other)
    let there = try await other.workspace.read { reads in try reads.bundle(of: outcome.roots) }
    #expect(there == here.bundle)
    #expect(try await desk.desk.workspace.read { reads in try reads.page(home) }?.title == "Home")
    // The other device knows of no unfinished import, and the same tags are the same ones there.
    #expect(try await Importer(other.workspace).cleanUp() == 0)
    #expect(try await other.workspace.read { reads in try reads.bundle(of: outcome.roots) } == there)
  }

  // Any files.

  /// Whatever the folders, names and links are, every text comes in once, in the place its folder says, and every link leads to a page that is there.
  @Test func shouldKeepEveryTextWhereItWas() async throws {
    try await forAll(iterations: 12) { generator in
      let names = ["Plan", "plan", "Tide é", "a b", "2026-03-01", "x.y", "Über", "Notes", "%20", "#1", "[x]", "🌊", "CON"]
      var files = [String: String]()
      var folders = [""]
      for number in 0..<generator.int(in: 1...25) {
        let folder = generator.pick(from: folders)
        if generator.chance(0.3) { folders.append(ImportPath.joined(folder, generator.pick(from: names))) }
        let path = ImportPath.joined(folder, generator.pick(from: names) + ".md")
        let link = files.keys.sorted().first.map { "[link](</\($0)>)" } ?? ""
        files[path] = "text\(number)end [[\(generator.pick(from: names))]] \(link)\n\n![](\(generator.pick(from: names)).png)"
      }
      let desk = try ImportDesk(seed: UInt64(generator.int(in: 0...1_000_000)))
      let found = try await desk.bring(try desk.zip(files, as: "Any.zip"))
      let pages = found.bundle.pages
      let texts = pages.values.flatMap { found.lines($0) }.joined(separator: "\n")
      for text in files.values {
        let mark = text.prefix { $0 != " " }
        if texts.ranges(of: mark).count != 1 { throw FolioError(.importFile, "\(mark) is there \(texts.ranges(of: mark).count) times of \(files.keys.sorted())") }
      }
      for (id, content) in pages {
        if let parent = content.page.place.container.parent, pages[parent] == nil { throw FolioError(.importFile, "\(content.page.title) is in no page") }
        let targets = content.blocks.placed.values.flatMap { $0.block.text.targets.compactMap(\.page) + [$0.block.attributes.page].compactMap(\.self) }
        if targets.contains(where: { pages[$0] == nil }) { throw FolioError(.importFile, "\(content.page.title) leads nowhere") }
        if targets.contains(id), content.page.title.isEmpty { throw FolioError(.importFile, "a page without a title") }
      }
      if PageTree(found.bundle).ordered.count != pages.count { throw FolioError(.importFile, "a page is out of reach in \(files.keys.sorted())") }
    }
  }

  // Many.

  @Test func shouldBringInManyPages() async throws {
    let desk = try ImportDesk()
    for count in [400, 1_600] { _ = try desk.place(Self.notes(count), in: "Notes \(count)") }
    let grown = try await growth(from: 400) { count in
      let plan = try await desk.importer.plan([desk.folder.url.appending(path: "Notes \(count)")])
      #expect(plan.counts.pages == count)
    }
    #expect(grown < 8)
    let found = try await desk.bring(desk.folder.url.appending(path: "Notes 1600"))
    #expect(found.outline.count == 1_760)
    #expect(found.warnings.isEmpty)
  }
}
