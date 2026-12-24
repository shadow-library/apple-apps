import FolioCore
import Foundation
import ShadowAppShell
import ShadowCore
import Testing

@testable import Folio

/// A page in a workspace in memory, open in the editor, and a second writer standing for another device or for what sync brings.
@MainActor
final class EditorBench {
  let workspace: FolioWorkspace
  let page: PageID
  let unsaved = UnsavedWork()
  let model: PageEditorModel
  let view = UUID()

  init(_ blocks: [Block]) async throws {
    workspace = FolioWorkspace(try FolioStore.openInMemory())
    page = try await PageWrites(workspace).createPage(PageDraft(title: "Plan")).page
    model = PageEditorModel(page: page, workspace: workspace, fetch: { _ in throw CocoaError(.fileNoSuchFile) }, unsaved: unsaved)
    try await elsewhere { editor in
      for id in editor.tree.children(of: nil) { editor.delete([id]) }
      return editor.insert(blocks.map { BlockBranch($0) }, at: BlockPosition(index: 0))
    }
  }

  deinit { MainActor.assumeIsolated { model.stop() } }

  /// The ids of the page's own blocks, in order.
  var ids: [BlockID] { model.rows.map(\.id) }

  func open() async throws {
    model.start()
    try await until { self.model.phase != .loading }
  }

  func type(_ words: String, in id: BlockID, typed: Bool = false) {
    let text = RichText(words)
    if typed {
      let old = model.editor.tree.text(at: .text(id)) ?? .empty
      model.handle(.changed(text, from: old, selection: text.length..<text.length), at: .text(id), in: view)
    } else {
      model.type(text, at: .text(id), selection: text.length..<text.length, typed: false)
    }
  }

  func shown(_ id: BlockID) -> String? { model.block(id)?.block.text.plain }

  /// Edits the page as another device does, past the open editor.
  func elsewhere(_ command: (inout EditorState) -> EditorSelection?) async throws {
    let saver = EditorSaver(workspace)
    var editor = try await saver.open(page)
    _ = command(&editor)
    if let commit = editor.beginCommit() { _ = try await saver.save(commit) }
  }

  func stored() async throws -> [String] {
    let tree = try await EditorSaver(workspace).open(page).tree
    return tree.rows().compactMap { tree[$0.id]?.text.plain }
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
