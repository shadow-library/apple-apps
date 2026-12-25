import FolioCore
import Foundation
import ShadowAppShell
import ShadowDesignSystem

/// What the header and the options change. Whatever another device could have changed meanwhile is written as a whole value, and each change is one step to undo, which
/// puts back also what only a newer version can read.
extension PageModel {
  private var record: PageRecord? { contents.state.value??.header.page }

  func setIcon(_ icon: PageIcon?) {
    guard let record, record.icon != icon || record.hasUnknownIcon else { return }
    let page = page
    change(LocalizedStringResource("Change Icon", table: "Page"), from: record.keptIcon, to: Kept(icon)) { try await $0.setIcon($1, of: page) }
  }

  /// `turn` is when a cover was chosen whose picture had to be read first.
  func setCover(_ cover: PageCover?, since turn: PageSteps.Turn? = nil) {
    guard let record, record.cover != cover || record.hasUnknownCover else { return }
    change(record.keptCover, to: Kept(cover), since: turn)
  }

  /// Shows another part of the picture, and leaves the rest of the cover as it is.
  func placeCover(at offset: Int) {
    guard let record, record.keptCover.placed(at: offset) != record.keptCover else { return }
    change(record.keptCover, to: record.keptCover.placed(at: offset))
  }

  private func change(_ old: Kept<PageCover>, to new: Kept<PageCover>, since turn: PageSteps.Turn? = nil) {
    let page = page
    change(LocalizedStringResource("Change Cover", table: "Page"), from: old, to: new, since: turn) { try await $0.setCover($1, of: page) }
  }

  func setCover(from picture: CoverSource) {
    let turn = window.steps.turn
    window.perform(PageErrors.headline) { [self] in
      let file = try await picture.file(for: services.workspace)
      setCover(.image(file, offset: CoverPlacement.middle), since: turn)
    }
  }

  func setLayout(_ change: @escaping @Sendable (inout PageLayout) -> Void) {
    window.perform(PageErrors.headline) { [page, writes] in try await writes.setLayout(of: page, change) }
  }

  func setFavorite(_ isFavorite: Bool) {
    window.perform(PageErrors.headline) { [page, writes] in
      if isFavorite { try await writes.addFavorites([page]) } else { try await writes.removeFavorites([page]) }
    }
  }

  func setLocked(_ isLocked: Bool) {
    window.perform(PageErrors.headline) { [self] in
      // What was typed a moment ago is refused once the page is locked.
      if isLocked { await services.editors.flush(page) }
      try await writes.setLocked(isLocked, page)
    }
  }

  func restore() {
    window.perform(PageErrors.headline) { [page, writes, window] in
      let restored = try await writes.restore([page])
      let message =
        restored.movedToTop.isEmpty
        ? LocalizedStringResource("Page restored.", table: "Page") : LocalizedStringResource("Page restored to the top of your workspace.", table: "Page")
      window.say(message, systemImage: "arrow.uturn.backward")
    }
  }

  func deleteForever() {
    window.perform(PageErrors.headline) { [page, writes, window] in
      try await writes.deleteForever([page])
      window.navigator.forget(page)
      window.say(LocalizedStringResource("Page deleted.", table: "Page"), systemImage: "trash")
    }
  }

  /// The text of the page and everything around it, taken back in the order it was done.
  var undoTurn: UndoTurn {
    let text = editor.flatMap { $0.isEditable ? $0.steps : nil }
    return UndoTurn(text: text ?? UndoTurn.Ends(), page: window.steps.ends)
  }

  func undo() {
    if undoTurn.undo == .text, editor?.undo() == true { return }
    if undoTurn.undo == .page { window.steps.undo() }
  }

  func redo() {
    if undoTurn.redo == .text, editor?.redo() == true { return }
    if undoTurn.redo == .page { window.steps.redo() }
  }

  func showFind() { if let editor, editor.phase == .ready { find.show(on: editor) } }
  func findNext() { if find.isShown { find.next() } else { showFind() } }
  func findPrevious() { if find.isShown { find.previous() } else { showFind() } }

  func copyLink() {
    let words = PageTitle.shown(title.text)
    PagePasteboard.copy(text: words, blocks: BlockClipboard.data(RichText(words, InlineStyle(target: .page(page)))))
    window.say(LocalizedStringResource("Link copied.", table: "Page"), systemImage: "link")
  }

  /// The whole page as it is on screen, saved or not.
  func copyPage() {
    guard let editor else { return }
    let tree = editor.editor.tree
    let heading = BlockBranch(Block(.heading1, RichText(PageTitle.shown(title.text))))
    let branches = [heading] + tree.branches
    PagePasteboard.copy(text: MarkdownWriter.text(of: branches), html: HTMLWriter.document(branches), blocks: BlockClipboard.data(tree.branches))
    window.say(LocalizedStringResource("Page copied.", table: "Page"), systemImage: "doc.on.doc")
  }

  func addDatabase() {
    guard let editor else { return }
    editor.activate(view)
    editor.run(EditorCommand.insertDatabase)
  }

  // What a folder gets

  func addPage() { make { writes, folder in try await writes.createPage(in: folder).page } }

  func addFolder() { make { writes, folder in try await writes.createFolder(titled: "", in: folder) } }

  func addDatabasePage() {
    let draft = DatabaseDraft(viewName: String(localized: "Table", table: "Page"))
    make { writes, folder in try await writes.createDatabase(draft, in: folder).page }
  }

  /// A new page is opened at once: its title is the first thing it needs.
  private func make(_ create: @escaping @MainActor (PageWrites, PageContainer) async throws -> PageID) {
    window.perform(PageErrors.headline) { [page, writes, window] in window.navigator.push(.page(try await create(writes, .page(page)))) }
  }

  /// Makes links to this page of the places in another page where its name stands.
  func link(_ blocks: [BlockID], of source: PageSummary) {
    let mentions = MentionWrites(services.workspace)
    window.perform(PageErrors.linking) { [page, services, window] in
      // The other page may be open with words that are not saved yet.
      await services.editors.flush(source.id)
      let linked = try await mentions.link(page, in: blocks, of: source.id)
      guard linked.count > 0 else { return }
      window.say(
        LocalizedStringResource("Linked from “\(PageTitle.shown(source))”.", table: "Page"), systemImage: "link",
        action: ShadowToastButton(LocalizedStringResource("Undo", table: "Page"), identifier: PageAccessibilityID.mentionUndo) {
          window.perform(PageErrors.linking) { try await mentions.undo(linked) }
        })
    }
  }

  func useTemplate() { navigator.sheet = .templatePicker(.blocks(page, after: nil)) }

  private func change<Value: Sendable>(
    _ name: LocalizedStringResource, from old: Value, to new: Value, since turn: PageSteps.Turn? = nil, write: @escaping @MainActor (PageWrites, Value) async throws -> Void
  ) {
    window.perform(PageErrors.headline) { [writes] in try await write(writes, new) }
    window.steps.register(name, since: turn ?? window.steps.turn) { [weak self] in self?.change(name, from: new, to: old, write: write) }
  }
}
