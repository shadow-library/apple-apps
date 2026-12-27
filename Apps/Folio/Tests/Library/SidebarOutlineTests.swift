import FolioCore
import Testing

@testable import Folio

@Suite("Library page outline", TestTimeLimit.quick)
@MainActor
struct SidebarOutlineTests {
  @MainActor
  private struct Window {
    let bench: LibraryBench
    let services: FolioServices
    let window: FolioWindowModel
    let outline: SidebarOutline

    init() async throws {
      bench = try await LibraryBench()
      services = LibraryServices.make(bench.workspace, defaults: try LibraryBench.defaults())
      window = FolioWindowModel()
      window.navigator.layout = .columns
      outline = SidebarOutline(services: services, window: window)
      services.library.start()
      let library = services.library
      try await LibraryBench.until { library.tree != nil }
      outline.refresh()
    }

    var shown: [PageID] { outline.lines.map(\.id) }
  }

  @Test("should reveal a page opened from elsewhere, and close its branch again when the owner goes elsewhere")
  func shouldRevealOnce() async throws {
    let window = try await Window()
    let bench = window.bench
    #expect(window.shown == [bench.work, bench.home, bench.archive])
    window.window.navigator.open(.page(bench.notes))
    window.outline.refresh()
    #expect(window.shown.contains(bench.notes))
    #expect(window.outline.sought == bench.notes)
    #expect(window.outline.selection == .place(.page(bench.notes)))
    #expect(window.services.library.openPages.isEmpty)
    window.window.navigator.open(.home)
    window.outline.refresh()
    #expect(window.shown == [bench.work, bench.home, bench.archive])
  }

  @Test("should put pages let go between two lines before the lower one, and below the last line behind it")
  func shouldInsertBetweenLines() async throws {
    let window = try await Window()
    let (bench, library) = (window.bench, window.services.library)
    func order() -> [PageID] { library.tree?.children(of: nil).map(\.id) ?? [] }
    window.outline.insert([bench.archive], at: 0)
    try await LibraryBench.until { order() == [bench.archive, bench.work, bench.home] }
    window.outline.refresh()
    window.outline.insert([bench.archive], at: 3)
    try await LibraryBench.until { order() == [bench.work, bench.home, bench.archive] }
    #expect(window.outline.drop == nil)
  }

  @Test("should keep what was revealed when the owner goes on from the sidebar")
  func shouldKeepRevealed() async throws {
    let window = try await Window()
    let bench = window.bench
    window.window.navigator.open(.page(bench.notes))
    window.outline.refresh()
    window.outline.choose(.place(.page(bench.ideas)))
    #expect(window.window.navigator.place == .page(bench.ideas))
    #expect(window.shown.contains(bench.ideas))
    #expect(window.services.library.openPages == [bench.work, bench.plan])
  }

  @Test("should mark the nearest line of a page that has none")
  func shouldMarkNearestLine() async throws {
    let window = try await Window()
    let bench = window.bench
    window.outline.choose(.place(.page(bench.work)))
    window.window.navigator.push(.page(bench.plan))
    #expect(window.outline.selection == .place(.page(bench.work)))
    // A click on that line goes back to it.
    window.outline.choose(.place(.page(bench.work)))
    let navigator = window.window.navigator
    try await LibraryBench.until { navigator.place == .page(bench.work) }
  }

  #if os(macOS)
    @Test("should keep its selection when a page with a line of its own is pushed, since the split view would take the page off again")
    func shouldKeepSelectionUnderAPushedPage() async throws {
      let window = try await Window()
      let bench = window.bench
      window.outline.choose(.place(.page(bench.work)))
      window.outline.setOpen(true, bench.work)
      window.window.navigator.push(.page(bench.plan))
      #expect(window.shown.contains(bench.plan))
      #expect(window.outline.selection == .place(.page(bench.work)))
    }
  #endif

  @Test("should open only the page the arrow keys rest on")
  func shouldRestBeforeOpening() async throws {
    let window = try await Window()
    let bench = window.bench
    let navigator = window.window.navigator
    window.outline.choose(.place(.page(bench.work)))
    window.outline.choose(.place(.page(bench.home)))
    window.outline.choose(.place(.page(bench.archive)))
    #expect(window.outline.selection == .place(.page(bench.archive)))
    #expect(navigator.place == .page(bench.work))
    try await LibraryBench.until { navigator.place == .page(bench.archive) }
  }

  @Test("should open, enter, leave and close a branch with the arrow keys")
  func shouldTurnBranches() async throws {
    let window = try await Window()
    let bench = window.bench
    window.outline.open(.place(.page(bench.work)))
    #expect(window.outline.expandSelection())
    #expect(window.shown.contains(bench.plan))
    #expect(window.outline.expandSelection())
    #expect(window.outline.selection == .place(.page(bench.plan)))
    #expect(window.outline.collapseSelection())
    #expect(window.outline.selection == .place(.page(bench.work)))
    #expect(window.outline.collapseSelection())
    #expect(window.shown == [bench.work, bench.home, bench.archive])
    #expect(!window.outline.collapseSelection())
  }

  @Test("should tell a favorite from its line in the tree")
  func shouldTellFavorite() async throws {
    let window = try await Window()
    let bench = window.bench
    try await PageWrites(bench.workspace).addFavorites([bench.home])
    let library = window.services.library
    try await LibraryBench.until { library.isFavorite(bench.home) }
    window.outline.choose(.favorite(bench.home))
    #expect(window.outline.selection == .favorite(bench.home))
    window.outline.refresh()
    #expect(window.outline.selection == .favorite(bench.home))
    window.outline.open(.place(.page(bench.home)))
    #expect(window.outline.selection == .place(.page(bench.home)))
  }

  @Test("should find the page to move beside, and none past the ends")
  func shouldFindNeighbors() async throws {
    let window = try await Window()
    let bench = window.bench
    #expect(window.outline.neighbor(of: bench.home, at: -1) == bench.work)
    #expect(window.outline.neighbor(of: bench.home, at: 1) == bench.archive)
    #expect(window.outline.neighbor(of: bench.work, at: -1) == nil)
    #expect(window.outline.neighbor(of: bench.ideas, at: 1) == nil)
  }

  @Test("should keep the open pages on this device")
  func shouldKeepOpenPages() async throws {
    let bench = try await LibraryBench()
    let defaults = try LibraryBench.defaults()
    let library = WorkspaceLibrary(workspace: bench.workspace, defaults: defaults)
    library.setOpen(true, [bench.work, bench.plan])
    library.setOpen(false, [bench.plan])
    #expect(WorkspaceLibrary(workspace: bench.workspace, defaults: defaults).openPages == [bench.work])
  }

  @Test("should look up a page that is not in the tree, and hear of its changes")
  func shouldLookUpRows() async throws {
    let bench = try await LibraryBench()
    let row = try await DatabaseWrites(bench.workspace).addRow(to: bench.clients, title: "Acme")
    let library = WorkspaceLibrary(workspace: bench.workspace, defaults: try LibraryBench.defaults())
    library.start()
    defer { library.stop() }
    try await LibraryBench.until { library.tree != nil }
    #expect(library.summary(of: row) == nil)
    try await LibraryBench.until { library.summary(of: row)?.title == "Acme" }
    try await PageWrites(bench.workspace).rename(row, to: "Acme Ltd")
    try await LibraryBench.until { library.summary(of: row)?.title == "Acme Ltd" }
  }
}
