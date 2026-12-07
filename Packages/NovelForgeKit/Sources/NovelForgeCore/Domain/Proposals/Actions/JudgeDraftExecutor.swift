import Foundation
import ShadowCore
import ShadowJobs
import ShadowStore

enum JudgeDraftExecutor: ProposalActionExecutor {
  static func execute(_ action: ProposalAction, in transaction: inout WriteTransaction) throws(ApplyError) -> String {
    guard case .actionJudgeDraft(let judge) = action.op.operation else { throw .noHandler(action.op.type) }
    let now = action.caller.now
    let request: NovelJobRequest
    do throws(ReviewRequestError) {
      request = try ReviewRequests.jobRequest(
        novel: action.novel, chapter: judge.chapter, kind: .judge, unrestricted: false, pace: nil, origin: JobActionRequest.origin(of: action)?.json ?? .null, at: now.date,
        unrestrictedAvailable: action.caller.unrestrictedAvailable,
        in: JobActionRequest.reading(transaction))
    } catch {
      throw JobActionRequest.refusal(error)
    }
    try JobActionRequest.enqueue(request, by: action, at: now, in: &transaction)
    return "requested a judge review of chapter \(judge.chapter)"
  }
}
