enum FinalizeReviewStatus: String, CaseIterable, Sendable {
  case preparing
  case ready
  case failed
  case applied
}

struct FinalizeReviewItem: Equatable, Sendable {
  static let withheldEvidence = "[excerpt withheld: unrestricted chapter]"

  var itemKey: String
  var category: FinalizeCategory
  var triage: FinalizeTriage
  var basis: FinalizeBasis
  var subjectKey: String
  var claim: String
  var evidence: String?
  var proposed: ProposedChange
  var flag: FinalizeFlag?
  var dependents: [String]?
  var decision: FinalizeDecision?
  var edited: ProposedChange?
  var reason: String?
  var autoKept: Bool
}

/// The author's answer to one item of a revision's review, keyed by (chapter, draft revision, item key) like `nf_finalize_decision`.
struct FinalizeAnswer: Equatable, Sendable {
  var itemKey: String
  var decision: FinalizeDecision
  var proposalDigest: String
  var edited: ProposedChange?
  var reason: String?
  var autoKept: Bool

  init(itemKey: String, decision: FinalizeDecision, proposalDigest: String, edited: ProposedChange? = nil, reason: String? = nil, autoKept: Bool = false) {
    self.itemKey = itemKey
    self.decision = decision
    self.proposalDigest = proposalDigest
    self.edited = edited
    self.reason = reason
    self.autoKept = autoKept
  }

  init(answering item: FinalizeReviewItem, decision: FinalizeDecision, edited: ProposedChange? = nil, reason: String? = nil) {
    self.init(itemKey: item.itemKey, decision: decision, proposalDigest: item.proposed.digest, edited: edited, reason: reason)
  }
}

let routineCategories: [FinalizeCategory] = [.appearance, .characterState, .relationship, .promise, .entity, .milestone]

func effectiveAutoKeep(_ chosen: [FinalizeCategory]?) -> [FinalizeCategory] {
  chosen ?? routineCategories
}
