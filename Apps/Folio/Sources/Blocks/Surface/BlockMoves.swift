import FolioCore

/// Puts blocks at the end of a page that is not the one on screen.
@MainActor
enum BlockMoves {
  static func append(_ branches: [BlockBranch], to page: PageID, editors: PageEditors, workspace: FolioWorkspace) async throws {
    let saver = EditorSaver(workspace)
    // A page open in another window has words that are not stored yet, which its own editor merges with what is written here.
    await editors.flush(page)
    var editor = try await saver.open(page)
    // Pasted, they get new ids. With their own they would be the very blocks of the page they come from, whose undo would take them back out of this one.
    guard editor.paste(branches) != nil, let commit = editor.beginCommit() else { throw FolioError(.absent, "Nothing to move") }
    _ = try await saver.save(commit)
  }
}
