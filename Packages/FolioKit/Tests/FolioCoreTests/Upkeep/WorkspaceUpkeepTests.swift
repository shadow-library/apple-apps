import Foundation
import ShadowCore
import ShadowSync
import Synchronization
import Testing

@testable import FolioCore

@Suite("WorkspaceUpkeep", TestTimeLimit.standard)
struct WorkspaceUpkeepTests {
  private struct Broken: Error {}

  private static func outcomes(_ report: UpkeepReport?) -> [String: UpkeepReport.Outcome] {
    Dictionary(uniqueKeysWithValues: (report?.entries ?? []).map { ($0.step.rawValue, $0.outcome) })
  }

  @Test func shouldRunEachStepAtItsPace() async throws {
    let desk = try TestDesk()
    let steps = [UpkeepStep("always", .eachTime) { _ in 1 }, UpkeepStep("hourly", .hourly) { _ in 2 }, UpkeepStep("daily", .daily) { _ in 3 }]
    func names() async -> [String] { await WorkspaceUpkeep(desk.workspace, steps: steps).run()?.entries.map(\.step.rawValue) ?? [] }
    #expect(await names() == ["always", "hourly", "daily"])
    desk.advance(by: 59 * 60)
    #expect(await names() == ["always"])
    desk.advance(by: 60)
    #expect(await names() == ["always", "hourly"], "how long ago a step ran outlives the app")
    desk.advance(by: 19 * 3_600)
    #expect(await names() == ["always", "hourly", "daily"])
    desk.advance(by: -40 * 86_400)
    #expect(await names() == ["always", "hourly", "daily"], "a clock that went back holds nothing up")
  }

  @Test func shouldRunHourlyStepsAgainOnANewDay() async throws {
    let desk = try TestDesk()
    desk.advance(by: 14.5 * 3_600)
    let upkeep = WorkspaceUpkeep(desk.workspace, steps: [UpkeepStep("hourly", .hourly) { _ in 0 }])
    #expect(await upkeep.run()?.entries.count == 1)
    desk.advance(by: 20 * 60)
    #expect(await upkeep.run()?.entries.isEmpty == true)
    desk.advance(by: 15 * 60)
    #expect(await upkeep.run()?.entries.count == 1)
  }

  @Test func shouldReportAFailureAndCarryOn() async throws {
    let desk = try TestDesk()
    let upkeep = WorkspaceUpkeep(
      desk.workspace, recurring: { workspace in throw FolioError.absent(PageID(UUID()).ref) }, trash: { _ in 4 })
    let report = await upkeep.run(isCaughtUp: true)
    let outcomes = Self.outcomes(report)
    #expect(outcomes == ["conflicts": .done(0), "recurring": .failed(FolioError.Code.absent.rawValue), "trash": .done(4), "versions": .done(0), "attachments": .done(0)])
    #expect(report?.count(.trash) == 4 && report?.failures.map(\.step) == [.recurring])
    let broken = WorkspaceUpkeep(desk.workspace, steps: [UpkeepStep("broken", .daily) { _ in throw Broken() }])
    #expect(await broken.run()?.failures.count == 1)
    #expect(await broken.run()?.failures.count == 1, "a step that failed is due again at once")
  }

  @Test func shouldNotRunTwiceAtOnce() async throws {
    let desk = try TestDesk()
    let (entered, enter) = AsyncStream<Void>.makeStream()
    let (left, leave) = AsyncStream<Void>.makeStream()
    let upkeep = WorkspaceUpkeep(
      desk.workspace,
      steps: [
        UpkeepStep("slow", .eachTime) { _ in
          enter.yield()
          for await _ in left { break }
          return 1
        }
      ])
    let first = Task { await upkeep.run() }
    for await _ in entered { break }
    #expect(await upkeep.run() == nil)
    leave.yield()
    #expect(await first.value?.entries.count == 1)
    leave.yield()
    #expect(await upkeep.run()?.entries.count == 1)
  }

  @Test func shouldStopWhenCancelled() async throws {
    let desk = try TestDesk()
    let ran = Mutex([String]())
    let steps = ["one", "two"].map { name in
      UpkeepStep(UpkeepStep.Name(rawValue: name), .eachTime) { _ in
        ran.withLock { $0.append(name) }
        withUnsafeCurrentTask { $0?.cancel() }
        return 0
      }
    }
    let report = await Task { await WorkspaceUpkeep(desk.workspace, steps: steps).run() }.value
    #expect(ran.withLock { $0 } == ["one"] && report?.entries.count == 1)
  }

  @Test func shouldKeepConflictsThinVersionsAndFreeFiles() async throws {
    let (desk, other) = (try TestDesk(), try TestDesk(seed: 2))
    let block = Block(.paragraph, "start")
    let page = try await desk.addPage("Shared", [BlockBranch(block)])
    for _ in 0..<3 {
      try await desk.edit(page) { tree in tree.update(block.id) { $0.text.append("!") } }
      try await VersionWrites(desk.workspace).snapshotIfNeeded(page)
      desk.advance(by: 700)
    }
    try await desk.send(to: other)
    try await desk.edit(page) { tree in tree.update(block.id) { $0.text = "mine" } }
    other.advance(by: 3 * 86_400)
    try await other.edit(page) { tree in tree.update(block.id) { $0.text = "theirs" } }
    _ = try await desk.workspace.addFile(Data("nobody's".utf8), name: "a", type: "public.data")
    try await other.send(to: desk)
    desk.advance(by: 2 * 86_400)
    let upkeep = WorkspaceUpkeep(desk.workspace, recurring: { _ in 0 }, trash: { _ in 0 })
    let outcomes = Self.outcomes(await upkeep.run(isCaughtUp: true))
    #expect(outcomes == ["conflicts": .done(1), "recurring": .done(0), "trash": .done(0), "versions": .done(2), "attachments": .done(1)])
    #expect(try await desk.workspace.versions(of: page).count == 1)
  }

  @Test func shouldDeleteForGoodOnlyOnceCaughtUp() async throws {
    let desk = try TestDesk()
    let upkeep = WorkspaceUpkeep(desk.workspace, recurring: { _ in 0 }, trash: { _ in 1 })
    #expect(Self.outcomes(await upkeep.run())["trash"] == nil)
    #expect(await upkeep.run(isCaughtUp: true)?.count(.trash) == 1, "the step stayed due")
    #expect(Self.outcomes(await upkeep.run(isCaughtUp: true))["trash"] == nil, "and is noted like any other once it ran")
  }

  @Test func shouldNotDeleteWhatAnotherDeviceRestored() async throws {
    let (desk, other) = (try TestDesk(), try TestDesk(seed: 2))
    let page = try await desk.addPage("Taken back")
    try await desk.pages.trash([page])
    try await desk.send(to: other)
    other.advance(by: 86_400)
    try await other.pages.restore([page])
    desk.advance(by: 31 * 86_400)
    let upkeep = WorkspaceUpkeep(desk.workspace, language: .english)
    #expect(await upkeep.run()?.failures.isEmpty == true)
    try await other.send(to: desk)
    #expect(await upkeep.run(isCaughtUp: true)?.count(.trash) == 0)
    #expect(try await desk.workspace.read { try $0.isLive(page) })
  }

  @Test func shouldLeaveAFreshFileAloneAndRunInMemory() async throws {
    let desk = try TestDesk()
    _ = try await desk.workspace.addFile(Data("just added".utf8), name: "a", type: "public.data")
    #expect(await WorkspaceUpkeep(desk.workspace, steps: [.attachments]).run()?.count(.attachments) == 0)
    let memory = FolioWorkspace(try FolioStore.openInMemory())
    #expect(await WorkspaceUpkeep(memory, recurring: { _ in 0 }, trash: { _ in 0 }).run(isCaughtUp: true)?.failures.isEmpty == true)
  }

  @Test func shouldMakeRecurringPagesAndForgetWhatIsGoneForGood() async throws {
    let desk = try TestDesk()
    let writes = PageWrites(desk.workspace)
    let template = try await desk.templates.create(.page, named: "Daily")
    try await desk.templates.setRecurrence(RecurrenceRule(.daily, start: desk.workspace.moment().today), of: template.id)
    let page = try await desk.addPage("Gone")
    let block = Block(.toggle, "Closed")
    try await desk.edit(page) { $0.insert([BlockBranch(block)], at: BlockPosition(index: 0)) }
    try await FoldStore(desk.workspace).save([block.id], on: page)
    try await writes.trash([page])
    let upkeep = WorkspaceUpkeep(desk.workspace, language: .english)
    #expect(await upkeep.run()?.count(.recurring) == 1)
    desk.advance(by: 31 * 86_400)
    #expect(await upkeep.run(isCaughtUp: true)?.count(.trash) == 1)
    #expect(try await desk.workspace.read { try $0.page(page) } == nil)
    #expect(try await FoldStore(desk.workspace).folded(on: page).isEmpty)
  }
}
