import Foundation
import ShadowCore
import ShadowStore

enum FinalizeExecutor: ProposalActionExecutor {
  static func execute(_ action: ProposalAction, in transaction: inout WriteTransaction) throws(ApplyError) -> String {
    guard case .actionFinalize(let finalize) = action.op.operation else { throw .noHandler(action.op.type) }
    let (novel, origin) = (action.novel, origin(of: action))
    let chapter = try handlerDomain { () throws(DomainError) in
      try ChapterFinalize.finalize(novel: novel, chapter: finalize.upTo, by: .author, origin: origin, in: &transaction)
    }
    return "finalized chapter \(chapter)"
  }

  private static func origin(of action: ProposalAction) -> JSONValue {
    guard let session = action.proposal.card.session else { return .null }
    return NovelJobOrigin.json(session: session, message: action.proposal.card.message, proposal: action.proposal.id, opIndex: action.index)
  }
}
