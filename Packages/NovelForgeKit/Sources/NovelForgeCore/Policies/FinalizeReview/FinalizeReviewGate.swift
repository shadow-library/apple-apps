import ShadowCore
import ShadowText

enum FinalizeReviewError: ShadowError, Equatable {
  case preparing
  case readingFailed
  case proseChanged
  case unanswered(count: Int)
  case strandedReveal(StrandedReveal)
  case editRefused(FinalizeEditRefusal)

  var code: String {
    switch self {
    case .preparing: "FRV_002"
    case .readingFailed: "FRV_003"
    case .proseChanged: "FRV_004"
    case .unanswered: "FRV_005"
    case .strandedReveal: "FRV_006"
    case .editRefused: "FRV_009"
    }
  }

  var errorDescription: String? {
    switch self {
    case .preparing: "The Story Bible updates are still being read from the approved revision — try again in a moment"
    case .readingFailed: "Reading the Story Bible updates from this chapter failed — prepare the review again"
    case .proseChanged: "The prose changed since it was approved, so its finalize review no longer applies — approve it again"
    case .unanswered(let count): "Review the Story Bible updates first: \(count) still need an answer"
    case .strandedReveal(let stranded):
      "This chapter reveals \(stranded.facts.joined(separator: ", ")), which needs milestone \(stranded.milestone) — keep the milestone as reached, or revise the plan or the prose"
    case .editRefused(let refusal): "An edited update must keep its kind and the record it is about — \(refusal.reason)"
    }
  }
}

struct ReviewedRevision: Sendable {
  var revision: String
  var body: String
}

/// One read of a revision as the commit sees it; a requested read that is not ready yet is `preparing`, one whose job failed is `failed`.
struct FinalizeReviewSnapshot: Sendable {
  var draftRevision: String
  var sourceHash: String
  var status: FinalizeReviewStatus
  var items: [FinalizeReviewItem]
}

struct StrandedReveal: Equatable, Sendable {
  var milestone: String
  var facts: [String]
}

func isReviewCurrent(_ review: FinalizeReviewSnapshot, _ draft: ReviewedRevision) -> Bool {
  review.draftRevision.jsEquals(draft.revision) && review.sourceHash == hashReviewedBody(draft.body)
}

func unreachedClaims(_ items: [FinalizeReviewItem]) -> [FinalizeReviewItem] {
  items.filter { item in
    guard item.category == .milestone, item.flag != .unclaimedMilestone else { return false }
    if item.decision == .skipped { return true }
    guard case .milestone(let milestone) = effectiveChange(item) else { return false }
    return !milestone.reached
  }
}

func strandedReveals(_ items: [FinalizeReviewItem]) -> StrandedReveal? {
  guard let stranded = unreachedClaims(items).first(where: { !($0.dependents ?? []).isEmpty }) else { return nil }
  return StrandedReveal(milestone: stranded.subjectKey, facts: stranded.dependents ?? [])
}

func reviewRefusal(_ reviews: [FinalizeReviewSnapshot], _ draft: ReviewedRevision) -> FinalizeReviewError? {
  guard let review = reviews.first(where: { $0.draftRevision.jsEquals(draft.revision) }) else { return .preparing }
  if !isReviewCurrent(review, draft) { return .proseChanged }
  switch review.status {
  case .applied: return nil
  case .preparing: return .preparing
  case .failed: return .readingFailed
  case .ready: break
  }
  let open = openItems(review.items).count
  if open > 0 { return .unanswered(count: open) }
  return strandedReveals(review.items).map(FinalizeReviewError.strandedReveal)
}
