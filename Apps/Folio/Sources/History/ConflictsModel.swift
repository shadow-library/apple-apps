import FolioCore
import Foundation
import Observation
import ShadowAppShell
import ShadowDesignSystem

/// The texts that wait for the owner's choice, on one page or on all of them, and how they are settled.
@MainActor
@Observable
final class ConflictsModel {
  /// Nil for the whole workspace.
  let page: PageID?
  let list = ReadObserver<ConflictList>()
  let work = HistoryWork()
  var attempts = 0
  @ObservationIgnored private let workspace: FolioWorkspace
  @ObservationIgnored private let editors: PageEditors

  init(page: PageID? = nil, workspace: FolioWorkspace, editors: PageEditors) {
    self.page = page
    self.workspace = workspace
    self.editors = editors
  }

  var items: [ConflictItem] { list.state.value?.items ?? [] }
  var groups: [ConflictGroup] { ConflictGroup.groups(of: items) }

  func observe() async {
    let page = page
    await list.run {
      workspace.observe(ConflictList.kinds) { reads in
        guard let page else { return try ConflictList.load(in: reads) }
        return try ConflictList.load(on: page, in: reads)
      }
    }
  }

  /// `said` gets the words for the owner, with a button that takes the choice back where something was let go, and whether other conflicts are left.
  func settle(_ items: [ConflictItem], _ choice: ConflictChoice, in window: FolioWindowModel, said: @escaping @MainActor (ShadowToast, _ remains: Bool) -> Void) {
    let (workspace, editors) = (workspace, editors)
    let ids = items.map(\.id)
    let remains = self.items.contains { !ids.contains($0.id) }
    work.run {
      let pages = Set(items.map(\.page)).sorted()
      for page in pages { await editors.flush(page) }
      // The text that is replaced stays in the page's history once Undo is no longer offered.
      if choice == .useKept { for page in pages { try await VersionWrites(workspace).snapshotIfNeeded(page, reason: .beforeRestore) } }
      let count = try await ConflictWrites(workspace).resolve(ids, choice)
      guard count > 0 else { return }
      said(ShadowToast(choice.said(of: count), systemImage: "checkmark", action: Self.undo(items, choice, workspace, editors, window)), remains)
    }
  }

  private static func undo(
    _ items: [ConflictItem], _ choice: ConflictChoice, _ workspace: FolioWorkspace, _ editors: PageEditors, _ window: FolioWindowModel
  ) -> ShadowToastButton? {
    guard items.allSatisfy({ $0.canReopen(after: choice) }) else { return nil }
    return ShadowToastButton(LocalizedStringResource("Undo", table: "History"), identifier: HistoryAccessibilityID.conflictsUndo) {
      window.perform(HistoryErrors.headline) {
        for page in Set(items.map(\.page)).sorted() { await editors.flush(page) }
        try await ConflictWrites(workspace).reopen(items)
      }
    }
  }
}
