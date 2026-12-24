import FolioCore
import ShadowDesignSystem
import Testing

@testable import Folio

@Suite("Library page actions", TestTimeLimit.quick)
@MainActor
struct PageActionsTests {
  private func actions(_ bench: LibraryBench) throws -> PageActions {
    let window = FolioWindowModel()
    window.navigator.layout = .columns
    return PageActions(services: LibraryServices.make(bench.workspace, defaults: try LibraryBench.defaults()), window: window)
  }

  private func isTrashed(_ page: PageID, in bench: LibraryBench) async throws -> Bool {
    try await bench.workspace.read { try PageHeader.load(page, in: $0)?.standing.isTrashed ?? true }
  }

  @Test("should leave a page that goes to the trash, and return to it when that is taken back")
  func shouldLeaveTrashedPage() async throws {
    let bench = try await LibraryBench()
    let actions = try actions(bench)
    let navigator = actions.window.navigator
    navigator.open(.page(bench.home))
    navigator.push(.page(bench.notes))
    actions.trash([bench.plan])
    try await LibraryBench.until { actions.window.toasts.current != nil }
    #expect(navigator.place == .page(bench.home))
    #expect(try await isTrashed(bench.notes, in: bench))
    let undo = try #require(actions.window.toasts.current?.action)
    undo.perform()
    try await LibraryBench.until { navigator.place == .page(bench.notes) }
    #expect(try await !isTrashed(bench.notes, in: bench))
  }

  @Test("should stay on a page that was in the trash before")
  func shouldStayOnTrashedPage() async throws {
    let bench = try await LibraryBench()
    let actions = try actions(bench)
    _ = try await PageWrites(bench.workspace).trash([bench.archive])
    actions.window.navigator.open(.page(bench.archive))
    actions.trash([bench.home])
    try await LibraryBench.until { actions.window.toasts.current != nil }
    #expect(actions.window.navigator.place == .page(bench.archive))
  }

  @Test("should move a page back to where it was")
  func shouldUndoMove() async throws {
    let bench = try await LibraryBench()
    let actions = try actions(bench)
    try await actions.moving([bench.notes], to: .page(bench.archive))
    #expect(try await bench.tree().children(of: bench.archive).map(\.id) == [bench.notes])
    let undo = try #require(actions.window.toasts.current?.action)
    undo.perform()
    let deadline = ContinuousClock.now + .seconds(20)
    while try await bench.tree().children(of: bench.plan).map(\.id) != [bench.notes, bench.ideas], ContinuousClock.now < deadline { await Task.yield() }
    #expect(try await bench.tree().children(of: bench.plan).map(\.id) == [bench.notes, bench.ideas])
  }

  @Test("should open a new subpage above the page it was made from")
  func shouldShowNewPage() async throws {
    let bench = try await LibraryBench()
    let actions = try actions(bench)
    let navigator = actions.window.navigator
    navigator.open(.page(bench.plan))
    let made = try await actions.make(.page, titled: "Draft", in: .page(bench.plan))
    actions.show(made, from: bench.plan)
    #expect(navigator.root == .page(bench.plan))
    #expect(navigator.path == [.page(made)])
    let row = try await actions.make(.page, titled: "Acme", in: .database(bench.clients))
    actions.show(row, from: bench.clients)
    #expect(navigator.root == .page(row))
  }
}
