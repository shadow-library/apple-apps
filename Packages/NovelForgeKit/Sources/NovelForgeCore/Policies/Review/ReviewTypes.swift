struct DraftFinding: Equatable, Sendable {
  var severity: ReviewFindingSeverity
  var category: ReviewFindingCategory
  var text: String
  var evidence: String?

  init(severity: ReviewFindingSeverity, category: ReviewFindingCategory, text: String, evidence: String? = nil) {
    self.severity = severity
    self.category = category
    self.text = text
    self.evidence = evidence
  }
}

struct ReviewCompliance: Equatable, Sendable {
  var compliant: Bool
  var issues: [String]
}

struct ReviewOutcome: Equatable, Sendable {
  var disposition = ChapterReviewDisposition.clear
  var verdict: String?
  var note: String?
  var findings: [ReviewFinding] = []
  var checked: [String] = []
  var briefCompliance: ReviewCompliance?
  var readabilityCompliance: ReviewCompliance?
  var endingCompliance: ReviewCompliance?
  var knowledgeCompliance: ReviewCompliance?
  var metrics: [String: Double]?
}

struct ReviewedText: Equatable, Sendable {
  var draftRevision: String?
  var bodyHash: String

  init(draftRevision: String?, bodyHash: String) {
    self.draftRevision = draftRevision
    self.bodyHash = bodyHash
  }

  init(draftRevision: String?, body: String) {
    self.init(draftRevision: draftRevision, bodyHash: hashReviewedBody(body))
  }
}

enum JudgeSeverity: String, Sendable {
  case hard
  case soft
}

struct JudgeOutputFinding: Equatable, Sendable {
  var severity: JudgeSeverity
  var text: String
}

struct JudgeOutput: Equatable, Sendable {
  var verdict: String
  var findings: [JudgeOutputFinding]
  var endingCompliance: ReviewCompliance?
  var knowledgeCompliance: ReviewCompliance?
  var briefCompliance: ReviewCompliance?
  var readabilityCompliance: ReviewCompliance?

  init(
    verdict: String, findings: [JudgeOutputFinding] = [], endingCompliance: ReviewCompliance? = nil, knowledgeCompliance: ReviewCompliance? = nil,
    briefCompliance: ReviewCompliance? = nil, readabilityCompliance: ReviewCompliance? = nil
  ) {
    self.verdict = verdict
    self.findings = findings
    self.endingCompliance = endingCompliance
    self.knowledgeCompliance = knowledgeCompliance
    self.briefCompliance = briefCompliance
    self.readabilityCompliance = readabilityCompliance
  }
}

struct JudgeEvidence: Sendable {
  var output: JudgeOutput?
  var hasBrief: Bool
  var hasEndingContract: Bool
  var lockedFromReader: [DisclosureFact]
  var hiddenFromCast: [DisclosureFact]
  var leaks: [KnowledgeLeakIssue]
}

enum ReviewOutputDisposition: String, Sendable {
  case approve
  case revisionRequested = "revision_requested"
}

enum EditorialSeverity: String, Sendable {
  case blocking
  case suggestion
}

struct EditorialFinding: Equatable, Sendable {
  var severity: EditorialSeverity
  var text: String
  var evidence: String?
}

enum ProofreadKind: String, CaseIterable, Sendable {
  case grammar
  case spelling
  case punctuation
  case tense
  case pov
  case name
  case reference
}

struct ProofreadSlip: Equatable, Sendable {
  var kind: ProofreadKind
  var quote: String
  var fix: String
  var reason: String?
}

struct ReviewOutput: Equatable, Sendable {
  var disposition: ReviewOutputDisposition
  var note: String?
  var findings: [EditorialFinding]?
  var proofreading: [ProofreadSlip]?

  init(disposition: ReviewOutputDisposition, note: String? = nil, findings: [EditorialFinding]? = nil, proofreading: [ProofreadSlip]? = nil) {
    self.disposition = disposition
    self.note = note
    self.findings = findings
    self.proofreading = proofreading
  }
}
