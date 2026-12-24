import FolioCore
import Foundation
import ShadowSync
import Testing

@testable import Folio

/// One page in a workspace in memory, changed as another device would change it.
@MainActor
struct HistoryBench {
  let workspace: FolioWorkspace
  let editors: PageEditors
  let page: PageID
  let block = Block(.paragraph, "One")

  init() async throws {
    workspace = FolioWorkspace(try FolioStore.openInMemory())
    editors = PageEditors(workspace: workspace, fetch: Self.fetch)
    page = try await PageWrites(workspace).createPage(PageDraft(title: "Plan")).page
    let block = block
    try await edit { editor in
      for id in editor.tree.children(of: nil) { editor.delete([id]) }
      return editor.insert([BlockBranch(block)], at: BlockPosition(index: 0))
    }
  }

  nonisolated static let fetch: AttachmentStore.Fetch = { _ in throw CocoaError(.fileNoSuchFile) }

  func edit(_ command: (inout EditorState) -> EditorSelection?) async throws {
    let saver = EditorSaver(workspace)
    var editor = try await saver.open(page)
    _ = command(&editor)
    if let commit = editor.beginCommit() { _ = try await saver.save(commit) }
  }

  func write(_ text: String) async throws {
    let length = try await self.text().utf16.count
    try await edit { $0.replaceText(at: TextSelection(.text(block.id), 0..<length), with: RichText(text)) }
  }

  func text() async throws -> String {
    let tree = try await EditorSaver(workspace).open(page).tree
    return tree[block.id]?.text.plain ?? ""
  }

  /// As a sync leaves one behind.
  func addConflict(_ text: RichText, keptAt: Int64, on block: BlockID? = nil) async throws {
    let conflict = ConflictRecord(id: .new(), page: page, block: block ?? self.block.id, text: text, keptAt: keptAt)
    try await workspace.write { _, transaction in _ = try conflict.create(in: &transaction) }
  }

  func conflicts() async throws -> [ConflictItem] {
    let page = page
    return try await workspace.read { reads in try ConflictList.load(on: page, in: reads).items }
  }

  func until(_ limit: Duration = .seconds(20), _ isTrue: () async throws -> Bool) async throws {
    let clock = ContinuousClock()
    let end = clock.now + limit
    while try await !isTrue() {
      try #require(clock.now < end, "It did not happen in time.")
      try await Task.sleep(for: .milliseconds(10))
    }
  }
}
