import FolioCore
import Foundation
import ShadowCore

@testable import Folio

/// A workspace in memory with a small tree:
///
///     Work (folder)
///       Plan
///         Notes
///         Ideas
///       Clients (database)
///     Home
///     Archive (folder)
@MainActor
struct LibraryBench {
  let workspace: FolioWorkspace
  let work: PageID
  let plan: PageID
  let notes: PageID
  let ideas: PageID
  let clients: PageID
  let home: PageID
  let archive: PageID

  init() async throws {
    workspace = FolioWorkspace(try FolioStore.openInMemory())
    let writes = PageWrites(workspace)
    work = try await writes.createFolder(titled: "Work", in: .workspace)
    plan = try await writes.createPage(PageDraft(title: "Plan"), in: .page(work)).page
    notes = try await writes.createPage(PageDraft(title: "Notes"), in: .page(plan)).page
    ideas = try await writes.createPage(PageDraft(title: "Ideas"), in: .page(plan)).page
    clients = try await writes.createDatabase(DatabaseDraft(title: "Clients", viewName: "Table"), in: .page(work)).page
    home = try await writes.createPage(PageDraft(title: "Home"), in: .workspace).page
    archive = try await writes.createFolder(titled: "Archive", in: .workspace)
  }

  func tree() async throws -> SidebarTree { try await workspace.read { try SidebarTree.load(in: $0) } }
  func tags() async throws -> TagList { try await workspace.read { try TagList.load(in: $0) } }
  func tag(_ name: String) async throws -> TagRecord? { try await tags().tag(named: name) }

  /// Defaults of its own, so that tests never meet what another one kept.
  static func defaults() throws -> UserDefaults {
    guard let defaults = UserDefaults(suiteName: "com.shadow.apps.folio.tests.\(UUID().uuidString)") else { throw CocoaError(.featureUnsupported) }
    return defaults
  }

  static func until(_ isTrue: @MainActor () async throws -> Bool) async throws {
    let deadline = ContinuousClock.now + .seconds(20)
    while try await !isTrue() {
      if ContinuousClock.now > deadline { throw CocoaError(.userCancelled) }
      try await Task.sleep(for: .milliseconds(5))
    }
  }
}
