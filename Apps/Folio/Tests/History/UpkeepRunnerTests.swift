import FolioCore
import Foundation
import Synchronization
import Testing

@testable import Folio

/// A workspace whose day the test turns.
@MainActor
private final class UpkeepWorld {
  let workspace: FolioWorkspace

  private final class Clock: Sendable {
    /// Begins at the real time, which the store stamps its writes with.
    let now = Mutex(Date())
  }

  private let clock: Clock

  init() throws {
    let clock = Clock()
    self.clock = clock
    workspace = FolioWorkspace(try FolioStore.openInMemory(), clock: { clock.now.withLock { $0 } }, zone: { .gmt })
  }

  func advance(days: Int) { clock.now.withLock { $0 += TimeInterval(days) * 86_400 } }

  func trashPage() async throws -> PageID {
    let writes = PageWrites(workspace)
    let page = try await writes.createPage(PageDraft(title: "Old")).page
    try await writes.trash([page])
    advance(days: 31)
    return page
  }

  func has(_ page: PageID) async throws -> Bool { try await workspace.read { try $0.page(page) != nil } }
}

@Suite("Upkeep", TestTimeLimit.quick)
@MainActor
struct UpkeepRunnerTests {
  @Test func shouldHoldTheStepsUntilTheyAreBegun() async throws {
    let world = try UpkeepWorld()
    let runner = UpkeepRunner(workspace: world.workspace) { .trusted }
    defer { runner.stop() }
    runner.beginSteps()
    runner.start()
    runner.runIfDue()
    #expect(!runner.status.isRunning && runner.status.lastRun == nil)
    runner.beginSteps()
    try await LibraryBench.until { runner.status.lastRun != nil }
  }

  @Test func shouldDeleteForGoodOnlyOnceCaughtUp() async throws {
    let world = try UpkeepWorld()
    let page = try await world.trashPage()
    let expiry = Mutex<ExpiryClock?>(nil)
    let runner = UpkeepRunner(workspace: world.workspace) { expiry.withLock { $0 } }
    defer { runner.stop() }
    runner.start()
    runner.beginSteps()
    try await LibraryBench.until { runner.status.lastRun != nil }
    #expect(try await world.has(page))
    expiry.withLock { $0 = .trusted }
    runner.runIfDue()
    try await LibraryBench.until { try await !world.has(page) }
  }

  @Test func shouldMakeTheRecurringPageOfADayThatBeginsWhileTheAppIsOpen() async throws {
    let world = try UpkeepWorld()
    let services = LibraryServices.make(world.workspace, defaults: try LibraryBench.defaults())
    let templates = TemplateWrites(world.workspace)
    let template = try await templates.create(.page, named: "Daily")
    try await templates.setRecurrence(RecurrenceRule(.daily, start: world.workspace.moment().today), of: template.id)
    func pages() async throws -> Int { try await world.workspace.read { try $0.pages(in: .workspace).count } }
    services.start()
    services.upkeep.beginSteps()
    try await LibraryBench.until { try await pages() == 1 && !services.upkeep.status.isRunning }
    world.advance(days: 1)
    services.day.refresh()
    try await LibraryBench.until { try await pages() == 2 }
    await services.stop()
  }
}
