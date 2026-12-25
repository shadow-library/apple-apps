import FolioCore
import Foundation
import Observation

/// Changes rows and cells for a screen: each change is one step for the Undo command, and a failure is said in the window.
@MainActor
@Observable
final class RowChanges {
  @ObservationIgnored let workspace: FolioWorkspace
  @ObservationIgnored let window: FolioWindowModel

  init(workspace: FolioWorkspace, window: FolioWindowModel) {
    self.workspace = workspace
    self.window = window
  }

  var writes: DatabaseWrites { DatabaseWrites(workspace) }

  /// `name` is what the Edit menu adds to Undo. A change that changed nothing leaves no step. `turn` is when it was begun, for one that may be made only once its page
  /// has gone.
  func apply(_ name: LocalizedStringResource, since turn: PageSteps.Turn? = nil, _ work: @escaping @MainActor (DatabaseWrites) async throws -> RowPatch) {
    let turn = turn ?? window.steps.turn
    window.perform(DatabaseErrors.headline) { [self] in register(try await work(writes), named: name, since: turn) }
  }

  @discardableResult
  func register(_ patch: RowPatch, named name: LocalizedStringResource, since turn: PageSteps.Turn) -> Int? {
    patch.isEmpty ? nil : Self.register(Step(patch: patch), named: name, since: turn, workspace, window)
  }

  /// For the button of a toast, which takes back what it names and nothing that was done since.
  func undo(_ patch: RowPatch, step: Int?) {
    if let step, window.steps.undo(step: step) { return }
    window.perform(DatabaseErrors.headline) { [writes] in try await writes.undo(patch) }
  }

  /// The step holds the workspace and not the rows' screen, which can close before it: a panel, or a database that was scrolled away.
  @discardableResult
  private static func register(
    _ step: Step, named name: LocalizedStringResource, since turn: PageSteps.Turn, _ workspace: FolioWorkspace, _ window: FolioWindowModel
  ) -> Int? {
    window.steps.register(name, since: turn) { [weak window] in if let window { takeBack(step, named: name, workspace, window) } }
  }

  /// The opposite step has to be registered at once, or it would not become the redo; its patch comes once the write has ended.
  private static func takeBack(_ step: Step, named name: LocalizedStringResource, _ workspace: FolioWorkspace, _ window: FolioWindowModel) {
    let opposite = Step(patch: nil)
    register(opposite, named: name, since: window.steps.turn, workspace, window)
    window.perform(DatabaseErrors.headline) {
      await step.waitForWriting()
      guard let patch = step.patch else { return }
      let task = Task { try await DatabaseWrites(workspace).undo(patch) }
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
