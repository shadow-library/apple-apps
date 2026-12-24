import FolioCore
import Foundation
import Observation
import ShadowAppShell

/// What the sidebar, the menus and the sheets show of the workspace: read once for all windows, and kept live while it is open.
@MainActor
@Observable
final class WorkspaceLibrary {
  /// Nil until it is read for the first time.
  private(set) var tree: SidebarTree?
  private(set) var tags: TagList?
  private(set) var settings: SettingsRecord?
  private(set) var conflictCount = 0
  /// Pages this device brought back, until the owner has seen them.
  private(set) var recovered: [RecoveredPage] = []
  private(set) var failure: PresentedError?
  /// Pages whose subpages the sidebar shows, on this device.
  private(set) var openPages: Set<PageID>
  /// Rises when the tree or the open pages change, so that a view need not compare them.
  private(set) var revision = 0
  /// Pages the tree does not hold, such as rows, that a menu has asked for.
  private var others: [PageID: PageSummary] = [:]

  /// What the list of conflicts holds.
  var waitingCount: Int { conflictCount + recovered.count }

  @ObservationIgnored private let workspace: FolioWorkspace
  @ObservationIgnored private let defaults: UserDefaults
  @ObservationIgnored private var following: [Task<Void, Never>] = []
  @ObservationIgnored private var asked: Set<PageID> = []
  @ObservationIgnored private var followingOthers: Task<Void, Never>?

  init(workspace: FolioWorkspace, defaults: UserDefaults) {
    self.workspace = workspace
    self.defaults = defaults
    openPages = Set((defaults.stringArray(forKey: Self.openPagesKey) ?? []).compactMap { PageID($0) })
  }

  func start() {
    guard following.isEmpty else { return }
    failure = nil
    follow(SidebarTree.kinds) {
      try SidebarTree.load(in: $0)
    } take: { library, tree in
      library.tree = tree
      library.revision += 1
    }
    follow(TagList.kinds) {
      try TagList.load(locale: .current, in: $0)
    } take: {
      $0.tags = $1
    }
    follow(ConflictList.kinds) {
      try ConflictList.count(in: $0)
    } take: {
      $0.conflictCount = $1
    }
    follow {
      RecoveredPages($0).observe()
    } take: {
      $0.recovered = $1
    }
    follow([.settings]) {
      try $0.settings()
    } take: {
      $0.settings = $1
    }
  }

  func stop() {
    for task in following { task.cancel() }
    following = []
    followingOthers?.cancel()
    followingOthers = nil
    asked = []
  }

  func retry() {
    stop()
    start()
  }

  /// What is known of a page now. One that the tree does not hold is looked up, and whoever asked hears of it once it is here.
  func summary(of page: PageID) -> PageSummary? {
    if let found = tree?[page] ?? others[page] { return found }
    if tree != nil { ask(for: page) }
    return nil
  }

  func isFavorite(_ page: PageID) -> Bool { tree?.favorites.contains { $0.id == page } ?? false }

  func setOpen(_ isOpen: Bool, _ pages: some Sequence<PageID>) {
    let changed = isOpen ? openPages.union(pages) : openPages.subtracting(pages)
    guard changed != openPages else { return }
    openPages = changed
    revision += 1
    let kept = changed.count > Self.rememberedPages ? changed.filter { tree?[$0] != nil } : changed
    defaults.set(kept.map(\.text).sorted(), forKey: Self.openPagesKey)
  }

  private func ask(for page: PageID) {
    guard asked.insert(page).inserted else { return }
    let pages = Array(asked)
    followingOthers?.cancel()
    followingOthers = Task { [weak self, workspace] in
      let found = workspace.observe([.page]) { reads in try pages.compactMap { try reads.page($0).map(PageSummary.init) } }
      do {
        for try await summaries in found { self?.others = Dictionary(summaries.map { ($0.id, $0) }) { first, _ in first } }
      } catch is CancellationError {
        return
      } catch {
        self?.asked = []
      }
    }
  }

  private func follow<Value: Sendable & Equatable>(
    _ kinds: Set<FolioKind>, read: @escaping @Sendable (IndexReads) throws -> Value, take: @escaping @MainActor (WorkspaceLibrary, Value) -> Void
  ) {
    follow({ $0.observe(kinds, read) }, take: take)
  }

  private func follow<Value: Sendable & Equatable>(
    _ values: @escaping @MainActor (FolioWorkspace) -> AsyncThrowingStream<Value, any Error>, take: @escaping @MainActor (WorkspaceLibrary, Value) -> Void
  ) {
    following.append(
      Task { [weak self, workspace] in
        do {
          for try await value in values(workspace) {
            guard let self else { return }
            take(self, value)
          }
        } catch is CancellationError {
          return
        } catch {
          self?.failure = FolioErrors.presented(error)
        }
      })
  }

  private static let openPagesKey = "com.shadow.apps.folio.sidebar.open"
  private static let rememberedPages = 2_000
}
