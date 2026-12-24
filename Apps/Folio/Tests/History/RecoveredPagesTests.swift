import FolioCore
import Foundation
import ShadowStore
import Testing

@testable import Folio

@MainActor
@Suite("Pages that came back", TestTimeLimit.standard)
struct RecoveredPagesTests {
  @Test("should count a page that was brought back among what waits until it is dismissed")
  func shouldTellOfARecoveredPage() async throws {
    let (here, away) = (try await HistoryBench(), FolioWorkspace(try FolioStore.openInMemory()))
    try await send(here.workspace, to: away)
    try await PageWrites(away).trash([here.page])
    try await PageWrites(away).emptyTrash()
    try await here.write("Never sent")
    let library = WorkspaceLibrary(workspace: here.workspace, defaults: try LibraryBench.defaults())
    library.start()
    defer { library.stop() }
    try await here.until { library.tree != nil }
    #expect(library.waitingCount == 0)

    let changes = try await away.store.pendingChanges(limit: .max)
    _ = try await here.workspace.store.applyRemote(changes.map(\.line))
    try await ConflictKeeper(here.workspace).keep()
    try await here.until { library.recovered.count == 1 }
    let page = try #require(library.recovered.first)
    #expect(page.page.title == "Plan" && page.id != here.page && library.waitingCount == 1)
    let palette = PaletteModel(page: nil)
    await palette.load(from: here.workspace)
    #expect(palette.sections.flatMap(\.items).contains { $0.target == .action(.conflicts) })

    try await RecoveredPages(here.workspace).dismiss([page.id])
    try await here.until { library.waitingCount == 0 }
    #expect(try await here.workspace.read { try $0.page(page.id)?.title } == "Plan", "the page itself stays")
  }

  private func send(_ workspace: FolioWorkspace, to other: FolioWorkspace) async throws {
    let changes = try await workspace.store.pendingChanges(limit: .max)
    _ = try await other.store.applyRemote(changes.map(\.line))
    if let last = changes.last { try await workspace.store.dropChanges(through: last.sequence) }
  }
}
