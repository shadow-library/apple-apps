import FolioCore
import Foundation
import Observation

/// Changes rows and cells for a screen: each change is one step for the Undo command, and a failure is said in the window.
@MainActor
@Observable
final class RowChanges {
  @ObservationIgnored let workspace: FolioWorkspace
  @ObservationIgnored let window: FolioWindowModel
  /// The window's own; set by the view that shows the rows, since only a view can ask for it.
  @ObservationIgnored weak var undoManager: UndoManager?

  init(workspace: FolioWorkspace, window: FolioWindowModel) {
    self.workspace = workspace
    self.window = window
  }

  var writes: DatabaseWrites { DatabaseWrites(workspace) }

  /// `name` is what the Edit menu adds to Undo. A change that changed nothing leaves no step.
  func apply(_ name: LocalizedStringResource, _ work: @escaping @MainActor (DatabaseWrites) async throws -> RowPatch) {
    window.perform(DatabaseErrors.headline) { [self] in
      let patch = try await work(writes)
      register(Step(patch: patch), named: name)
    }
  }

  func register(_ patch: RowPatch, named name: LocalizedStringResource) { register(Step(patch: patch), named: name) }

  private func register(_ step: Step, named name: LocalizedStringResource) {
    guard step.patch?.isEmpty != true, let undoManager else { return }
    undoManager.registerUndo(withTarget: self) { changes in changes.takeBack(step, named: name) }
    undoManager.setActionName(String(localized: name))
  }

  /// The opposite step has to be registered while the undo manager is still undoing, or it would not become the redo; its patch comes once the write has ended.
  private func takeBack(_ step: Step, named name: LocalizedStringResource) {
    let opposite = Step(patch: nil)
    register(opposite, named: name)
    window.perform(DatabaseErrors.headline) { [writes] in
      await step.waitForWriting()
      guard let patch = step.patch else { return }
      let task = Task { try await writes.undo(patch) }
      opposite.writing = task
      opposite.patch = try await task.value
    }
  }

  private final class Step {
    var patch: RowPatch?
    var writing: Task<RowPatch, any Error>?

    init(patch: RowPatch?) {
      self.patch = patch
    }

    func waitForWriting() async {
      if patch == nil, let writing { patch = try? await writing.value }
    }
  }
}
