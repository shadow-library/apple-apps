import Foundation
import GRDB
import ShadowStore

@testable import FolioCore

extension TestDesk {
  var pages: PageWrites { PageWrites(workspace) }
  var tags: TagWrites { TagWrites(workspace) }

  func make(_ title: String, in container: PageContainer = .workspace, at position: PagePosition = .last) async throws -> PageID {
    try await pages.createPage(PageDraft(title: title), in: container, at: position).page
  }

  func page(_ id: PageID) async throws -> PageRecord? { try await workspace.read { try $0.page(id) } }
  func sidebar() async throws -> SidebarTree { try await workspace.read { try SidebarTree.load(in: $0) } }
  func header(_ id: PageID) async throws -> PageHeader? { try await workspace.read { try PageHeader.load(id, in: $0) } }

  /// The whole tree as indented titles.
  func outline() async throws -> [String] {
    let tree = try await sidebar()
    return tree.lines(open: Set(tree.lines(open: []).map(\.id)).union(try await workspace.read { try $0.stubs("").map(\.id) })).map { line in
      String(repeating: " ", count: line.depth) + line.page.title
    }
  }

  func titles(in container: PageContainer) async throws -> [String] { try await workspace.read { try $0.pages(in: container).map(\.title) } }

  /// Pages that the blocks of a page's body show, in reading order.
  func links(on page: PageID) async throws -> [PageID] {
    let tree = try await blocks(of: page)
    return tree.ordered.compactMap { tree[$0] }.filter { $0.type == .pageLink || $0.type == .databaseView }.compactMap(\.attributes.page)
  }

  func changeCount() async throws -> Int { try await workspace.store.pendingChanges(limit: .max).count }

  /// The code of the error a call throws.
  func refusal(_ body: () async throws -> Void) async -> FolioError.Code? {
    do {
      try await body()
      return nil
    } catch { return (error as? FolioError)?.reason ?? "unexpected" }
  }
}
