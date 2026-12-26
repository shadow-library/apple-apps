import Foundation
import NovelForgeCore
import Observation
import ShadowAI
import ShadowAppShell
import ShadowCore
import ShadowJobs
import ShadowStore

/// One novel's Waiting on you, read once for the compact badge and the home it opens, or for the chat's tray: both count the rows the home lists.
@MainActor
@Observable
final class PendingModel {
  private let observer = ReadObserver<PendingSnapshot>()
  private(set) var generation = 0

  var state: Loadable<PendingSnapshot> { observer.state }

  var changesAt: Date? { observer.state.value?.changesAt }

  func list(replica: ReplicaID, standing: JobsStanding) -> PendingList {
    observer.state.value.map { PendingItems.list($0, replica: replica, standing: standing) } ?? .empty
  }

  func observe(_ context: NovelContext, now: LeaseInstant) async {
    let (store, query) = (context.store, PendingQuery(novel: context.novel, replica: context.store.replica, now: now))
    await observer.run { store.observeReads { transaction in try PendingSnapshot.load(query, in: transaction) } }
  }

  func retry() {
    generation += 1
  }
}

/// Where a row takes the author.
nonisolated enum PendingDestination: Equatable, Sendable {
  /// The chat holding the card, scrolled to it.
  case chat(UUID, ChatFocusTarget)
  /// Plan cards staged with no chat, shown with Plan next chapter.
  case plans
  /// A card no listed chat holds, presented in place.
  case card(UUID)
  case chapter(Int)
  /// The approved chapter's read of its Story Bible updates, presented in place.
  case finalize(Int)

  @MainActor static func of(_ item: PendingItem, listed: (UUID) -> Bool) -> PendingDestination? {
    switch item.kind {
    case .chat(let chat):
      if chat.isPlan { return .plans }
      if let session = ChatTrayText.chat(of: chat, listed: listed) { return .chat(session, chat.target) }
      return chat.card.map { .card($0) }
    case .review(let chapter, _): return .chapter(chapter)
    case .finalize(let chapter, _): return .finalize(chapter)
    case .job(let job): return .chapter(job.chapter)
    }
  }
}

/// What a row does when tapped or when one of its buttons is: navigation goes through the novel's navigator, a job's action runs on this device's runtime
/// behind the provider gate and stays on screen, and the finalize dialog, the provider and consent sheets, a refusal and the stop confirmation are presented
/// by the screen holding the rows.
@MainActor
@Observable
final class PendingActions {
  var finalizing: Int?
  var card: UUID?
  var failure: PresentedError?
  var stopping: PendingJob?
  let gate = ProviderGate()

  func open(_ destination: PendingDestination, navigator: NovelNavigator, chats: ChatNovelModel?) {
    switch destination {
    case .chat(let session, let target):
      navigator.show(.chat)
      chats?.reveal(target, in: session)
    case .plans:
      navigator.show(.chat)
      chats?.waiting.revealPlans()
    case .chapter(let chapter): navigator.openAbove(.reader, ReaderRoute.chapter(chapter))
    case .finalize(let chapter): finalizing = chapter
    case .card(let proposal): card = proposal
    }
  }

  /// Cancel asks first, as the chapter's strip does; Review Permission opens the consent sheet the runtime waits for; a start asks for a provider first.
  func perform(_ action: ChapterJobLine.Action, on job: PendingJob, novel: UUID, runtime: JobRuntime?, services: AIServices) async {
    guard let runtime else {
      failure = JobsErrors.notRunningHere
      return
    }
    let start: JobLineStart
    switch action {
    case .runHere: start = .runHere(job.line.job)
    case .resume: start = .resume(job.line.job)
    case .tryAgain: start = .tryAgain(job.line.job)
    case .retryRead: start = .retryRead(novel: novel, chapter: job.chapter, shown: job.line.job)
    case .allow:
      gate.ask(runtime.consentNeeded)
      return
    case .cancel:
      stopping = job
      return
    }
    await gate.start(start, on: runtime, services: services) { [weak self] in self?.failure = $0 }
  }

  func stop(_ job: PendingJob, runtime: JobRuntime?) async {
    stopping = nil
    guard let runtime else {
      failure = JobsErrors.notRunningHere
      return
    }
    failure = await runtime.cancel(job.line.job)
  }
}
