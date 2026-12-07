import ShadowText

struct TurnPolicyContext: Sendable {
  var authorMessage: String
  var mode: RefinementChatMode
  var justDiscussing: Bool
  var warnings: [String]
}

struct TurnSplit: Sendable, Equatable {
  let split: ChangeSetSplit
  /// Ideas left out because the author turned them down, or because they leaned on one that was.
  let droppedIdeas: [String]
}

extension ChangeSetSplit {
  fileprivate func holding(_ held: WriteHold) -> ChangeSetSplit {
    ChangeSetSplit(ops: ops, direct: direct, cards: cards, sources: sources, dispositions: dispositions, held: held)
  }
}

func splitTurnChangeSet(_ ops: [ChangeOp], context: TurnPolicyContext, state: WritePolicyState, rejectedIdeas: ([String]) -> Set<JSString>?) -> TurnSplit {
  func input(_ ops: [ChangeOp], _ ideas: IdeaHandling) -> WritePolicyInput {
    WritePolicyInput(
      ops: ops, authorMessage: context.authorMessage, mode: context.mode, ideas: ideas, justDiscussing: context.justDiscussing, hold: turnHold(context.warnings),
      state: state)
  }
  let split = WritePolicy.split(input(ops, .apply))
  let candidates = IdeaIdentity.filterableIdeaIds(split)
  if candidates.isEmpty { return TurnSplit(split: split, droppedIdeas: []) }
  guard let rejected = rejectedIdeas(candidates) else { return TurnSplit(split: WritePolicy.split(input(ops, .card)), droppedIdeas: []) }
  let filtered = IdeaIdentity.dropRejectedIdeas(split, rejected: rejected, current: state)
  if filtered.dropped.isEmpty { return TurnSplit(split: filtered.split, droppedIdeas: []) }
  let held = WritePolicy.split(input(filtered.split.ops, .apply)).held
  return TurnSplit(split: filtered.split.holding(held), droppedIdeas: filtered.dropped)
}
