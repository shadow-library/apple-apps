import FolioCore
import Foundation
import Observation
import ShadowAppShell

/// The title or the summary of an open page: typed freely, saved after a pause and before anything that needs the stored page, and one step to undo for each time it
/// was edited. Words that could not be saved are tried again, also when their page is not on screen any more.
@MainActor
@Observable
final class PageField {
  /// Counts the times the words were changed by something other than typing, which moves the caret.
  private(set) var replacements = 0
  private var draft = FieldDraft()

  @ObservationIgnored private let name: LocalizedStringResource
  @ObservationIgnored private let window: FolioWindowModel
  @ObservationIgnored private let write: @Sendable (String) async throws -> Void
  @ObservationIgnored private let unsaved: UnsavedWork
  @ObservationIgnored private let retryPause: Duration
  @ObservationIgnored private var token: UUID?
  @ObservationIgnored private var timer: Task<Void, Never>?
  @ObservationIgnored private var saving: Task<Void, Never>?
  /// The owner was told that these words could not be saved.
  @ObservationIgnored private var hasFailed = false
  /// The words when the owner began to edit.
  @ObservationIgnored private var before: (words: String, turn: PageSteps.Turn)?

  /// `name` is what the Edit menu adds to Undo.
  init(
    _ name: LocalizedStringResource, window: FolioWindowModel, unsaved: UnsavedWork = .shared, retryPause: Duration = .seconds(5),
    write: @escaping @Sendable (String) async throws -> Void
  ) {
    self.name = name
    self.window = window
    self.unsaved = unsaved
    self.retryPause = retryPause
    self.write = write
  }

  var text: String { draft.text }

  func type(_ words: String) {
    guard words != draft.text else { return }
    if before == nil { before = (draft.text, window.steps.turn) }
    draft.type(words)
    edited()
  }

  /// Something was typed that the words do not take: the field is drawn anew, since it holds it already.
  func refuse() { replacements += 1 }

  /// What the store holds now.
  func hear(_ words: String) { if draft.hear(words) { replacements += 1 } }

  /// The owner is done with the field for now: what they changed since they began becomes one step to undo.
  func endEditing() {
    let old = before
    before = nil
    saveSoon(after: .zero)
    if let old, old.words != draft.text { registerUndo(to: old.words, since: old.turn) }
    window.steps.fieldLeft()
  }

  func flush() async {
    timer?.cancel()
    await saving?.value
    save()
    await saving?.value
  }

  private func edited() {
    hasFailed = false
    guard draft.isUnsaved else { return settled() }
    // Held on purpose until the words are stored: the page can be left before that.
    if token == nil { token = unsaved.register { await self.flush() } }
    saveSoon(after: Self.pause)
  }

  private func settled() {
    timer?.cancel()
    if let token { unsaved.unregister(token) }
    token = nil
  }

  private func saveSoon(after pause: Duration) {
    timer?.cancel()
    timer = Task {
      if pause > .zero { try? await Task.sleep(for: pause) }
      if !Task.isCancelled { save() }
    }
  }

  private func save() {
    guard let words = draft.beginSave() else { return }
    saving = Task {
      do {
        try await write(words)
        if draft.endSave(succeeded: true) { replacements += 1 }
        if draft.isUnsaved { saveSoon(after: Self.pause) } else { settled() }
        hasFailed = false
      } catch {
        draft.endSave(succeeded: false)
        if !hasFailed { window.failure = FolioErrors.presented(error, headline: PageErrors.headline) }
        hasFailed = true
        // A page that was deleted meanwhile takes no words any more.
        if (error as? FolioError)?.reason == .absent { settled() } else { saveSoon(after: retryPause) }
      }
    }
  }

  private func registerUndo(to old: String, since turn: PageSteps.Turn) {
    window.steps.register(name, since: turn) { [weak self] in self?.takeBack(to: old) }
  }

  private func takeBack(to old: String) {
    let new = draft.text
    guard new != old else { return }
    draft.type(old)
    replacements += 1
    registerUndo(to: new, since: window.steps.turn)
    edited()
    saveSoon(after: .zero)
  }

  private static let pause = Duration.milliseconds(600)
}
