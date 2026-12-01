import Foundation
import ShadowCore
import ShadowJobs
import ShadowStore

/// The device that runs a card's actions: whether unrestricted writing is available to it (the build's flag narrowed by its age gate) and the lease clock
/// its job requests judge other devices' leases by, the job engine's own.
struct ProposalActionDevice: Sendable {
  let unrestrictedAvailable: Bool
  let leases: LeaseClock
}

/// One run of an action on this device: the replica that requests any job the action asks for, and the instant its request judges leases at.
struct ProposalActionCaller: Sendable {
  let requester: ReplicaID
  let unrestrictedAvailable: Bool
  let now: LeaseInstant
}

/// A selected action of an applied card, run after the card's content committed (proposal-apply.service.ts:224-226).
struct ProposalAction: Sendable {
  let proposal: ProposalRecord
  let index: Int
  let op: ChangeOp
  let caller: ProposalActionCaller

  var novel: UUID { proposal.novel }
  var requester: ReplicaID { caller.requester }
}

/// apps/novel-forge-server/src/modules/refinement/action-registry.ts:21: an executor reads every record it needs and throws before its first write; it
/// returns the summary its change settles with.
protocol ProposalActionExecutor {
  static func execute(_ action: ProposalAction, in transaction: inout WriteTransaction) throws(ApplyError) -> String
}

// action-registry.ts:27: an action with no executor reads "not yet available" and keeps its card's apply refused
public enum ProposalActionRegistry {
  public static func isRunnable(_ type: OpType) -> Bool { executor(for: type) != nil }

  static func executor(for type: OpType) -> (any ProposalActionExecutor.Type)? {
    switch type {
    case .actionApproveDraft: ApproveDraftExecutor.self
    case .actionFinalize: FinalizeExecutor.self
    case .actionAdvanceVolume: AdvanceVolumeExecutor.self
    case .actionGenerateChapter: GenerateChapterExecutor.self
    case .actionPlanChapter: PlanChapterExecutor.self
    case .actionJudgeDraft: JudgeDraftExecutor.self
    default: nil
    }
  }
}
