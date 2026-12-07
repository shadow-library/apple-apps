import Foundation
import NovelForgeCore
import Observation
import ShadowAppShell
import ShadowStore

nonisolated struct ChatChangesSnapshot: Equatable, Sendable {
  let page: Derived<ChatChangePage>
}

enum ChatChangesReport: Equatable {
  case reverted
  case rolledBack(ChatRollbackResult)

  var isStopped: Bool {
    guard case .rolledBack(let result) = self else { return false }
    return result.stoppedAt != nil || result.refusal != nil
  }
}

@MainActor
@Observable
final class ChatChangesModel {
  let context: NovelContext
  let revert: ChatRevertFlow
  private(set) var limit: Int
  private(set) var generation = 0
  private var finished: ChatChangesReport?
  private var dismissed: ChatRollbackResult?
  private let pageSize: Int
  private let observer = ReadObserver<ChatChangesSnapshot>()

  init(context: NovelContext, writer: any ChatProposalWriting, pageSize: Int = 30) {
    self.context = context
    self.pageSize = pageSize
    limit = pageSize
    revert = ChatRevertFlow(novel: context.novel, writer: writer)
    revert.onFinished = { [weak self] outcome in self?.finish(outcome) }
  }

  var state: Loadable<ChatChangesSnapshot> { observer.state }

  var page: ChatChangePage? { state.value?.page.value }

  var changes: [ChatChange] { page?.changes ?? [] }

  var hasMore: Bool { limit < page?.total ?? 0 }

  var isLocked: Bool { revert.isRunning }

  /// A rollback that stopped keeps what it undid before the stop, which the flow holds until it opens again.
  var report: ChatChangesReport? {
    if let finished { return finished }
    guard let partial = revert.rolledBack, partial.refusal != nil, partial != dismissed else { return nil }
    return .rolledBack(partial)
  }

  func observe() async {
    let (store, query) = (context.store, ChatChangeHistoryQuery(novel: context.novel, limit: limit))
    await observer.run { store.observeReads { transaction in ChatChangesSnapshot(page: try ChatChangeHistory.load(query, in: transaction).page) } }
  }

  func retry() {
    generation += 1
  }

  func showMore() {
    limit += pageSize
    generation += 1
  }

  func canRevert(_ change: ChatChange) -> Bool { change.isRevertible && !isLocked }

  func canRollBack(to change: ChatChange) -> Bool { !change.isReverted && !isLocked }

  func revert(_ change: ChatChange) {
    guard canRevert(change) else { return }
    finished = nil
    revert.open(.proposals([change.state.proposal]))
  }

  func rollBack(to change: ChatChange) {
    guard canRollBack(to: change) else { return }
    finished = nil
    revert.open(.rollback(after: change.state.proposal))
  }

  func dismissReport() {
    finished = nil
    dismissed = revert.rolledBack
  }

  private func finish(_ outcome: ChatRevertFlow.Outcome) {
    switch outcome {
    case .reverted: finished = .reverted
    case .rolledBack(let result): finished = .rolledBack(result)
    case .undone: finished = nil
    }
  }
}
