import Foundation
import ShadowCore
import ShadowStore
import ShadowSync
import ShadowTestSupport
import Testing

@testable import FolioCore

@Suite("WorkspaceHealth", TestTimeLimit.standard)
struct WorkspaceHealthTests {
  private static func move(_ page: PageID, to container: PageContainer, on desk: TestDesk) async throws {
    try await desk.workspace.write { _, transaction in try PageRecord.edit(page, in: &transaction) { $0.place = PagePlace(container, rank: .first) } }
  }

  @Test func shouldFindASoundWorkspaceSound() async throws {
    let desk = try TestDesk()
    let file = try await desk.workspace.addFile(Data("picture".utf8), name: "a.png", type: "public.png")
    var attributes = BlockAttributes()
    attributes.file = file
    let home = try await desk.addPage("Home", [BlockBranch(Block(.toggle, "a"), [BlockBranch(Block(.image, attributes: attributes))])])
    let database = try await desk.addPage("Tasks", in: .page(home), variant: .database)
    try await desk.addPage("Row", in: .database(database))
    let report = try await WorkspaceHealth(desk.workspace).check()
    #expect(
      report
        == HealthReport(unreadable: [:], orphanedPages: 0, orphanedRows: 0, loops: 0, orphanedBlocks: 0, looseBlocks: 0, missingFiles: 0, missingBytes: 0))
    #expect(try await WorkspaceHealth(desk.workspace).repair(folderTitle: "Recovered") == RepairReport(pages: 0, folder: nil))
  }

  @Test func shouldCountWhatIsDamaged() async throws {
    let desk = try TestDesk()
    let home = try await desk.addPage("Home", [BlockBranch(Block(.toggle, "a"), [BlockBranch(Block(.paragraph, "loose"))])])
    let gone = try await desk.addPage("Gone", [BlockBranch(Block(.paragraph, "left behind"))])
    let inside = try await desk.addPage("Inside", in: .page(gone))
    try await desk.addPage("Deeper", in: .page(inside))
    try await desk.addPage("Row", in: .database(.new()))
    try await desk.addPage("Later", in: .page(PageID(UUID())))
    var attributes = BlockAttributes()
    let file = FileReference(blob: .random(), name: "far.pdf", type: "com.adobe.pdf", bytes: 700)
    attributes.file = file
    let covered = try await desk.addPage("Files", [BlockBranch(Block(.file, attributes: attributes)), BlockBranch(Block(.file, attributes: attributes))])
    let root = try await desk.blocks(of: home).roots[0]
    try await desk.workspace.write { _, transaction in
      try PageRecord.edit(covered, in: &transaction) { $0.cover = .image(FileReference(blob: .random(), name: "c", type: "public.png", bytes: 30), offset: 0) }
      try PageRecord.purge(gone.ref, in: &transaction)
      try BlockRecord.remove(root, in: &transaction)
    }
    try await desk.workspace.store.write { transaction in
      _ = try transaction.set(BlockID.new().ref, ["type": "paragraph", "place": "nowhere"])
      _ = try transaction.set(PageID.new().ref, ["title": "Half"])
    }
    let report = try await WorkspaceHealth(desk.workspace).check()
    #expect(
      report
        == HealthReport(
          unreadable: [.block: 1, .page: 1], orphanedPages: 2, orphanedRows: 1, loops: 0, orphanedBlocks: 1, looseBlocks: 1, missingFiles: 2, missingBytes: 730))
    #expect(report.needsRepair)
  }

  @Test func shouldListEachMissingFileOnceSmallestFirst() async throws {
    let desk = try TestDesk()
    let held = try await desk.workspace.addFile(Data("here".utf8), name: "here.txt", type: "public.plain-text")
    let large = FileReference(blob: .random(), name: "large.pdf", type: "com.adobe.pdf", bytes: 700)
    let small = FileReference(blob: .random(), name: "small.png", type: "public.png", bytes: 30)
    let blocks = [large, held, small, large].map { file in
      var attributes = BlockAttributes()
      attributes.file = file
      return BlockBranch(Block(.file, attributes: attributes))
    }
    try await desk.addPage("Files", blocks)
    #expect(try await WorkspaceHealth(desk.workspace).missingFiles().map(\.name) == ["small.png", "large.pdf"])
  }

  @Test func shouldForgetAFaultThatWasMended() async throws {
    let desk = try TestDesk()
    let page = PageID.new()
    try await desk.workspace.store.write { transaction in _ = try transaction.set(page.ref, ["title": "Half"]) }
    let child = try await desk.addPage("Child", in: .page(page))
    var report = try await WorkspaceHealth(desk.workspace).check()
    #expect(report.unreadable == [.page: 1] && report.orphanedPages == 0, "a page whose parent cannot be read is where it belongs")
    try await desk.workspace.store.write { transaction in
      let whole = PageRecord(id: page, createdAt: 1, place: PagePlace(.workspace, rank: .first))
      _ = try transaction.set(page.ref, whole.members.values)
    }
    report = try await WorkspaceHealth(desk.workspace).check()
    #expect(report.unreadable.isEmpty && !report.needsRepair)
    #expect(try await desk.workspace.read { try $0.isLive(child) })
  }

  @Test func shouldBringLostPagesBackWithWhatIsInThem() async throws {
    let desk = try TestDesk()
    let home = try await desk.addPage("Home")
    let missing = PageID.new()
    let (first, second) = (try await desk.addPage("First", in: .page(missing)), try await desk.addPage("Second", in: .page(missing)))
    let child = try await desk.addPage("Child", in: .page(first))
    let row = try await desk.addPage("Row", in: .database(missing))
    let trashed = try await desk.addPage("Trashed", in: .page(missing))
    let property = PropertyID.new()
    try await desk.workspace.write { _, transaction in
      try PageRecord.edit(second, in: &transaction) { $0.place.rank = Rank.between(.first, nil) ?? .first }
      try PageRecord.edit(trashed, in: &transaction) { $0.trashedAt = 1 }
      try CellRecord(row: row, property: property, value: .checkbox(true)).save(in: &transaction)
    }
    let health = WorkspaceHealth(desk.workspace)
    #expect(try await health.repair() == RepairReport(pages: 3, folder: nil))
    let roots = try await desk.workspace.read { try $0.pages(in: .workspace) }
    #expect(roots.map(\.id) == [home, row, first, second])
    #expect(try await desk.workspace.read { try $0.ancestors(of: child) }.map(\.id) == [first])
    #expect(try await desk.workspace.read { try $0.cells(of: row) } == [property: .checkbox(true)])
    #expect(try await health.check().needsRepair == false)
    #expect(try await health.repair() == RepairReport(pages: 0, folder: nil))
  }

  @Test func shouldOpenALoopIntoAFolder() async throws {
    let (desk, other) = (try TestDesk(), try TestDesk(seed: 2))
    let (first, second) = (try await desk.addPage("First"), try await desk.addPage("Second"))
    let child = try await desk.addPage("Child", in: .page(second))
    try await desk.send(to: other)
    try await Self.move(first, to: .page(second), on: desk)
    try await Self.move(second, to: .page(first), on: other)
    try await desk.exchange(with: other)
    let health = WorkspaceHealth(desk.workspace)
    #expect(try await health.check().loops == 1)
    let report = try await health.repair(folderTitle: "Recovered")
    #expect(report.pages == 1)
    let folder = try #require(report.folder)
    #expect(try await desk.workspace.read { try $0.page(folder) }?.variant == .known(.folder))
    let path = try await desk.workspace.read { try $0.ancestors(of: child) }.map(\.id)
    #expect(path == [folder, min(first, second), max(first, second)] || path == [folder, second])
    _ = try await WorkspaceHealth(other.workspace).repair()
    try await desk.exchange(with: other)
    #expect(try await health.check().needsRepair == false)
    let places = (try await desk.workspace.read { try $0.pages(in: .workspace) }, try await other.workspace.read { try $0.pages(in: .workspace) })
    #expect(places.0 == places.1)
  }

  @Test func shouldLeaveThePageOfARemovedTemplateAlone() async throws {
    let desk = try TestDesk()
    let page = try await desk.addPage("Meeting", in: .template(.new()))
    let kept = try await desk.workspace.write { moment, transaction in
      let id: TemplateID = moment.newID()
      let root: PageID = moment.newID()
      try TemplateRecord(id: id, variant: .page, root: root, name: "Kept", rank: .first).create(in: &transaction)
      try PageRecord(id: root, createdAt: 1, title: "Kept", place: PagePlace(.template(id), rank: .first)).create(in: &transaction)
      try TemplateRecord.remove(id, in: &transaction)
      return root
    }
    #expect(try await WorkspaceHealth(desk.workspace).repair().pages == 1)
    #expect(try await desk.workspace.read { try $0.page(page) }?.place.container == .workspace)
    #expect(try await desk.workspace.read { try $0.page(kept) }?.place.container != .workspace)
  }

  @Test func shouldRepairAnyTangle() async throws {
    var generator = SeededGenerator(seed: 5)
    for _ in 0..<8 {
      let desk = try TestDesk()
      var pages = [PageID]()
      for index in 0..<14 { pages.append(try await desk.addPage("\(index)")) }
      let lost = PageID.new()
      let moves = pages.map { ($0, Int.random(in: 0..<16, using: &generator)) }
      try await desk.workspace.write { [pages] _, transaction in
        for (page, target) in moves {
          let container = target < 14 ? PageContainer.page(pages[target]) : target == 14 ? .page(lost) : .workspace
          try PageRecord.edit(page, in: &transaction) { $0.place = PagePlace(container, rank: .first) }
        }
      }
      let health = WorkspaceHealth(desk.workspace)
      let report = try await health.check()
      #expect(try await health.repair().pages == report.orphanedPages + report.loops)
      #expect(try await health.check().needsRepair == false)
      for page in pages { #expect(try await desk.workspace.read { try $0.isLive(page) }) }
    }
  }
}
