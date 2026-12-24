import FolioCore
import Foundation
import ShadowDesignSystem

/// What can be done with pages, the same wherever it is asked for. Whatever can be taken back is said with a way to take it back.
@MainActor
struct PageActions {
  let services: FolioServices
  let window: FolioWindowModel

  private var library: WorkspaceLibrary { services.library }
  private var navigator: FolioNavigator { window.navigator }
  private var writes: PageWrites { PageWrites(services.workspace) }

  /// Makes an untitled page, folder or database and opens it: a title is typed on the page itself. A folder's name is asked for right away, since it is what a folder
  /// is made for.
  func new(_ variant: PageVariant, in container: PageContainer) {
    window.perform(LibraryErrors.headline) {
      let made = try await make(variant, titled: "", in: container)
      if variant == .folder { navigator.sheet = .rename(made) } else { show(made, from: container.parent) }
    }
  }

  /// Makes a page at the top of the workspace and opens it, from the template chosen for this in the settings.
  func quickNote() {
    window.perform(LibraryErrors.headline) {
      switch try await services.workspace.read({ try QuickNote.load(in: $0) }) {
      case .blank: show(try await make(.page, titled: "", in: .workspace), from: nil)
      case .template(let template, let hasForm): use(template, hasForm: hasForm)
      }
    }
  }

  /// Makes a page from a template at the top of the workspace and opens it. One with questions asks them in the template sheet first.
  func use(_ template: TemplateID, hasForm: Bool) {
    guard !hasForm else {
      navigator.sheet = .templatePicker(.newPage(.workspace), chosen: template)
      return
    }
    window.perform(TemplateErrors.headline) {
      // The last words written into the template belong to it, although they may not be stored yet.
      if let root = try await services.workspace.read({ try $0.template(template)?.root }) { await services.editors.flush(root) }
      show(try await TemplateRunner(services.workspace, language: .device).create(template), from: nil)
    }
  }

  func make(_ variant: PageVariant, titled title: String, in container: PageContainer) async throws -> PageID {
    if case .database(let database) = container { return try await DatabaseWrites(services.workspace).addRow(to: database, title: title) }
    let made =
      switch variant {
      case .page: try await writes.createPage(PageDraft(title: title), in: container).page
      case .folder: try await writes.createFolder(titled: title, in: container)
      case .database: try await writes.createDatabase(Self.database(titled: title), in: container).page
      }
    if let parent = container.parent { library.setOpen(true, [parent]) }
    return made
  }

  private static func database(titled title: String) -> DatabaseDraft {
    let starter = DatabaseDraft.Starter(
      status: String(localized: "Status", table: "Workspace"), todo: String(localized: "To do", table: "Workspace"),
      active: String(localized: "In progress", table: "Workspace"), done: String(localized: "Done", table: "Workspace"), date: String(localized: "Date", table: "Workspace"))
    return DatabaseDraft(title: title, viewName: String(localized: "Table", table: "Workspace"), starter: starter)
  }

  func setFavorite(_ isFavorite: Bool, _ page: PageID) {
    window.perform(LibraryErrors.headline) {
      if isFavorite { try await writes.addFavorites([page]) } else { try await writes.removeFavorites([page]) }
    }
  }

  func moveFavorite(_ page: PageID, to position: PagePosition) {
    window.perform(LibraryErrors.headline) { try await writes.addFavorites([page], at: position) }
  }

  func duplicate(_ page: PageID) {
    window.perform(LibraryErrors.headline) {
      await services.editors.flush(page)
      let copy = try await writes.duplicate(page, suffix: String(localized: " copy", table: "Workspace"))
      window.say(
        LocalizedStringResource("Duplicated.", table: "Workspace"), systemImage: "plus.square.on.square",
        action: ShadowToastButton(LocalizedStringResource("Open", table: "Workspace"), identifier: LibraryAccessibilityID.toastOpen) { [navigator] in
          navigator.open(.page(copy))
        })
    }
  }

  func setLocked(_ isLocked: Bool, _ page: PageID) {
    window.perform(LibraryErrors.headline) {
      // What is still being typed could not be saved anymore once the page is locked.
      await services.editors.flush(page)
      try await writes.setLocked(isLocked, page)
      window.say(
        isLocked ? LocalizedStringResource("Page locked.", table: "Workspace") : LocalizedStringResource("Page unlocked.", table: "Workspace"),
        systemImage: isLocked ? "lock" : "lock.open")
    }
  }

  func move(_ pages: [PageID], to container: PageContainer, at position: PagePosition = .last) {
    window.perform(LibraryErrors.headline) { try await moving(pages, to: container, at: position) }
  }

  func moving(_ pages: [PageID], to container: PageContainer, at position: PagePosition = .last) async throws {
    for page in try await bodies(of: pages, and: container) { await services.editors.flush(page) }
    let origins = try await writes.origins(of: pages)
    let moved = try await writes.move(pages, to: container, at: position)
    guard !moved.isEmpty else { return }
    if let parent = container.parent, library.tree?[parent] != nil { library.setOpen(true, [parent]) }
    let place = try await name(of: container)
    window.say(
      LocalizedStringResource("Moved to \(place).", table: "Workspace"), systemImage: "arrow.turn.down.right",
      action: undo { actions in
        for page in try await actions.bodies(of: moved, and: container) { await actions.services.editors.flush(page) }
        try await actions.writes.putBack(origins)
      })
  }

  func trash(_ pages: [PageID]) {
    window.perform(LibraryErrors.headline) {
      for page in pages { await services.editors.flush(page) }
      let alreadyThere = try await shownInTrash()
      let trashed = try await writes.trash(pages)
      guard !trashed.isEmpty else { return }
      let before = navigator.visit
      for page in try await shownInTrash() where !alreadyThere.contains(page) { navigator.forget(page) }
      let after = navigator.visit
      window.say(
        LocalizedStringResource("Moved to the trash.", table: "Workspace"), systemImage: "trash",
        action: undo { actions in
          try await actions.writes.restore(trashed)
          // Back to where the owner was, unless they have gone on since.
          if before != after, actions.navigator.visit == after { actions.navigator.restore(root: before.root, path: before.path) }
        })
    }
  }

  func restore(_ pages: [PageID]) {
    window.perform(LibraryErrors.headline) {
      let restored = try await writes.restore(pages)
      guard let first = restored.pages.first else { return }
      window.say(
        restored.movedToTop.isEmpty
          ? LocalizedStringResource("Restored.", table: "Workspace") : LocalizedStringResource("Restored to the top of your workspace.", table: "Workspace"),
        systemImage: "arrow.uturn.backward",
        action: ShadowToastButton(LocalizedStringResource("Open", table: "Workspace"), identifier: LibraryAccessibilityID.toastOpen) { [navigator] in
          navigator.open(.page(first))
        })
    }
  }

  func undo(_ work: @escaping @MainActor (PageActions) async throws -> Void) -> ShadowToastButton {
    ShadowToastButton(LocalizedStringResource("Undo", table: "Workspace"), identifier: LibraryAccessibilityID.toastUndo) {
      window.perform(LibraryErrors.headline) { try await work(self) }
    }
  }

  private func name(of container: PageContainer) async throws -> String {
    guard let parent = container.parent else { return String(localized: "the top of your workspace", table: "Workspace") }
    let title = try await services.workspace.read { try $0.page(parent)?.title }
    return "“\(PageWords.title(title ?? ""))”"
  }

  /// Puts a tag on pages, as when they are dropped on it.
  func add(_ tag: TagRecord, to pages: [PageID]) {
    window.perform(LibraryErrors.headline) {
      let untagged = try await services.workspace.read { reads in try pages.filter { page in try !reads.pageTags(of: page).contains { $0.tag == tag.id } } }
      guard !untagged.isEmpty else { return }
      try await TagWrites(services.workspace).add(tag.id, to: untagged)
      window.say(
        LocalizedStringResource("Tagged with “\(tag.name)”.", table: "Workspace"), systemImage: "tag",
        action: undo { actions in try await TagWrites(actions.services.workspace).remove(tag.id, from: untagged) })
    }
  }

  /// A page made from the page on screen is one Back away from it; from anywhere else it is simply opened.
  func show(_ page: PageID, from parent: PageID?) {
    if let parent, navigator.page == parent { navigator.push(.page(page)) } else { navigator.open(.page(page)) }
  }

  /// The pages whose bodies show the moved ones or are about to: their editors must have nothing unsaved while blocks move between them.
  private func bodies(of pages: [PageID], and container: PageContainer) async throws -> Set<PageID> {
    let parents = try await services.workspace.read { reads in try pages.compactMap { try reads.page($0)?.place.container.parent } }
    return Set(parents + [container.parent].compactMap(\.self))
  }

  private func shownInTrash() async throws -> [PageID] {
    let visit = navigator.visit
    let shown = ([visit.root] + visit.path).compactMap(\.page)
    return try await services.workspace.read { reads in try shown.filter { try PageHeader.load($0, in: reads)?.standing.isTrashed ?? true } }
  }
}
