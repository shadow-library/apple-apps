import FolioCore
import Foundation
import ShadowDesignSystem
import Synchronization
import Testing

@testable import Folio

@Suite("Conflicts", TestTimeLimit.quick)
@MainActor
struct ConflictsTests {
  @Test func shouldSettleAConflictAndTakeThatBack() async throws {
    let bench = try await HistoryBench()
    try await bench.addConflict("Uno", keptAt: 1)
    let model = ConflictsModel(page: bench.page, workspace: bench.workspace, editors: bench.editors)
    let window = FolioWindowModel()
    let task = Task { await model.observe() }
    defer { task.cancel() }
    try await bench.until { model.items.count == 1 }
    var said: ShadowToast?
    var remained: Bool?
    model.settle(model.items, .useKept, in: window) {
      said = $0
      remained = $1
    }
    try await bench.until { said != nil && model.items.isEmpty }
    let used = try await bench.text()
    #expect(used == "Uno" && remained == false)
    try #require(said?.action).perform()
    try await bench.until { model.items.count == 1 }
    let back = try await bench.text()
    #expect(back == "One" && window.failure == nil)
  }

  @Test func shouldOfferNoUndoForKeepingBoth() async throws {
    let bench = try await HistoryBench()
    try await bench.addConflict("Uno", keptAt: 1)
    let model = ConflictsModel(workspace: bench.workspace, editors: bench.editors)
    var said: ShadowToast?
    model.settle(try await bench.conflicts(), .keepBoth, in: FolioWindowModel()) { toast, _ in said = toast }
    try await bench.until { said != nil }
    #expect(said?.action == nil)
  }

  @Test func shouldGroupByPageAndTellWhatTheTextWas() async throws {
    let bench = try await HistoryBench()
    try await bench.addConflict("Uno", keptAt: 1)
    try await bench.addConflict("Eins", keptAt: 2)
    try await bench.addConflict("Gone", keptAt: 3, on: .new())
    let items = try await bench.conflicts()
    let groups = ConflictGroup.groups(of: items)
    #expect(groups.map(\.page) == [bench.page] && groups.first?.items == items)
    let newest = try #require(items.first)
    #expect(newest.current == nil && ConflictSubject(newest) == .text(nil))
    #expect(ConflictSubject(try #require(items.last)) == .text(.paragraph))
    #expect(ConflictChoice.choices(isRemoved: true) == [.keepCurrent, .useKept])
  }

  @Test func shouldKeepTheFailureOfAStepThatWasNotDue() async throws {
    let workspace = FolioWorkspace(try FolioStore.openInMemory())
    let failing = UpkeepStep("trash", .eachTime) { _ in throw CocoaError(.fileNoSuchFile) }
    let (first, second) = (Date(timeIntervalSince1970: 1), Date(timeIntervalSince1970: 2))
    var status = UpkeepRunner.status(UpkeepStatus(isRunning: true), after: await WorkspaceUpkeep(workspace, steps: [failing]).run(), at: first)
    #expect(status.failures.keys.map(\.rawValue) == ["trash"] && status.lastRun == first && !status.isRunning)
    let other = WorkspaceUpkeep(workspace, steps: [UpkeepStep("other", .eachTime) { _ in 1 }])
    status = UpkeepRunner.status(status, after: await other.run(), at: second)
    #expect(status.failures.count == 1 && status.lastRun == second)
    status = UpkeepRunner.status(status, after: await WorkspaceUpkeep(workspace, steps: [UpkeepStep("trash", .eachTime) { _ in 0 }]).run(), at: second)
    #expect(status.failures.isEmpty)
  }

  @Test func shouldRunNoStepBeforeTheLaunchHasLookedAtTheStorage() async throws {
    let bench = try await HistoryBench()
    let asked = Mutex(0)
    let runner = UpkeepRunner(workspace: bench.workspace) {
      asked.withLock { $0 += 1 }
      return nil
    }
    runner.start()
    defer { runner.stop() }
    runner.runIfDue()
    #expect(!runner.status.isRunning)
    runner.beginSteps()
    try await bench.until { runner.status.lastRun != nil }
    #expect(asked.withLock { $0 } == 1 && runner.status.failures.isEmpty)
  }

  @Test func shouldSettleWhatASyncLeftBeforeTheAppIsStoppedAgain() async throws {
    let bench = try await HistoryBench()
    // The block says that already, which the lists of conflicts leave out and only the record shows.
    try await bench.addConflict("One", keptAt: 1)
    let page = bench.page
    let left = { try await bench.workspace.read { reads in try reads.conflicts(on: page).count } }
    let runner = UpkeepRunner(workspace: bench.workspace) {
      try? await Task.sleep(for: .milliseconds(200))
      return nil
    }
    await runner.settle()
    #expect(try await left() == 1, "a workspace that is closed is left alone")

    runner.start()
    defer { runner.stop() }
    await runner.settle()
    #expect(try await left() == 0)

    runner.beginSteps()
    try await bench.until { runner.status.isRunning }
    await runner.settle()
    #expect(!runner.status.isRunning && runner.status.lastRun != nil)
  }
}
