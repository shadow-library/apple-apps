import Foundation
import ShadowCore
import ShadowStore

enum GenerateChapterExecutor: ProposalActionExecutor {
  static func execute(_ action: ProposalAction, in transaction: inout WriteTransaction) throws(ApplyError) -> String {
    guard case .actionGenerateChapter(let generate) = action.op.operation else { throw .noHandler(action.op.type) }
    let now = action.caller.now
    let request: NovelJobRequest
    do throws(GenerationRequestError) {
      request = try GenerationRequests.jobRequest(
        novel: action.novel, chapter: generate.chapter, options: GenerationOptions(), origin: JobActionRequest.origin(of: action)?.json ?? .null, refusingDraft: true, at: now,
        unrestrictedAvailable: action.caller.unrestrictedAvailable, in: transaction)
    } catch {
      throw JobActionRequest.refusal(error)
    }
    try JobActionRequest.enqueue(request, by: action, at: now, in: &transaction)
    return "enqueued generation of chapter \(generate.chapter)"
  }
}
