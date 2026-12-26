import Foundation
import NovelForgeCore
import ShadowAppShell

/// Keeps an unsent message across launches: it saves when the app leaves the screen, and at once when the composer empties, so a sent message never returns.
@MainActor
final class ComposerDraftKeeper {
  var current: () -> ComposerDraft = { .empty }
  private let context: NovelContext
  private let owner: ComposerDraftOwner
  private let unsavedWork: UnsavedWork
  private var stored = ComposerDraft.empty
  private var registration: UUID?
  private var hasRestored = false

  init(context: NovelContext, owner: ComposerDraftOwner, unsavedWork: UnsavedWork = .shared) {
    self.context = context
    self.owner = owner
    self.unsavedWork = unsavedWork
  }

  isolated deinit {
    if let registration { unsavedWork.unregister(registration) }
  }

  /// The kept message, once, and only while nothing has been typed since.
  func restore() async -> ComposerDraft? {
    guard !hasRestored else { return nil }
    hasRestored = true
    guard let kept = try? await context.store.composerDraft(for: owner, novel: context.novel) else { return nil }
    stored = kept
    if current().isEmpty { return kept }
    changed()
    return nil
  }

  func changed() {
    let draft = current()
    guard draft != stored else { return unregister() }
    if draft.isEmpty { Task { await save() } }
    guard registration == nil else { return }
    registration = unsavedWork.register { [weak self] in await self?.save() }
  }

  func save() async {
    let draft = current()
    guard draft != stored, (try? await context.store.keepComposerDraft(draft, for: owner, novel: context.novel)) != nil else { return }
    stored = draft
    if current() == draft { unregister() }
  }

  private func unregister() {
    guard let registration else { return }
    unsavedWork.unregister(registration)
    self.registration = nil
  }
}
