import Foundation
import NovelForgeCore
import ShadowAppShell
import ShadowStore
import ShadowTestSupport
import Testing

@testable import NovelForge

@MainActor
@Suite("ComposerDraftKeeper", TestTimeLimit.standard)
struct ComposerDraftKeeperTests {
  @MainActor
  private final class Composer {
    var draft = ComposerDraft.empty
  }

  private func makeContext() async throws -> NovelContext {
    let store = try NovelForgeStore.openInMemory()
    let novel = try await store.writeDomain { transaction throws(DomainError) in try Library.create(NewNovel(title: "Ashfall"), in: &transaction) }
    return NovelContext(store: store, novel: novel)
  }

  private func keeper(_ context: NovelContext, _ composer: Composer, _ work: UnsavedWork) -> ComposerDraftKeeper {
    let keeper = ComposerDraftKeeper(context: context, owner: .opening, unsavedWork: work)
    keeper.current = { composer.draft }
    return keeper
  }

  @Test func shouldBringBackAnUnsentMessageAfterTheAppLeavesTheScreen() async throws {
    let context = try await makeContext()
    let (composer, work) = (Composer(), UnsavedWork())
    let first = keeper(context, composer, work)
    composer.draft = ComposerDraft(text: "What if Mara lies?", passages: [])
    first.changed()

    await work.flushAll()

    #expect(await keeper(context, Composer(), UnsavedWork()).restore() == composer.draft)
  }

  @Test func shouldNotReplaceWhatWasTypedBeforeTheRestore() async throws {
    let context = try await makeContext()
    let kept = Composer()
    kept.draft = ComposerDraft(text: "Old", passages: [])
    await keeper(context, kept, UnsavedWork()).save()
    let typed = Composer()
    typed.draft = ComposerDraft(text: "New", passages: [])

    #expect(await keeper(context, typed, UnsavedWork()).restore() == nil)
  }

  @Test func shouldStillHoldTheKeptMessageWhileItIsBroughtBack() async throws {
    let context = try await makeContext()
    let kept = Composer()
    kept.draft = ComposerDraft(text: "Old", passages: [])
    await keeper(context, kept, UnsavedWork()).save()
    let work = UnsavedWork()
    let restoring = keeper(context, Composer(), work)

    #expect(await restoring.restore() == kept.draft)
    await work.flushAll()

    #expect(await keeper(context, Composer(), UnsavedWork()).restore() == kept.draft)
  }

  @Test func shouldKeepNothingOnceTheMessageIsSent() async throws {
    let context = try await makeContext()
    let composer = Composer()
    composer.draft = ComposerDraft(text: "Send me", passages: [])
    let first = keeper(context, composer, UnsavedWork())
    await first.save()

    composer.draft = .empty
    await first.save()

    #expect(await keeper(context, Composer(), UnsavedWork()).restore() == nil)
  }
}
