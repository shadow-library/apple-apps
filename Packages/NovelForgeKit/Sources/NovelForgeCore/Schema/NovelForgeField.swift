enum CommonField: String, CaseIterable {
  case naturalKey = "natural_key"
  // Only create and restore write false, and they write every field; an edit never writes it; a removal writes true.
  case removed
}

public enum NovelField: String, CaseIterable {
  case name
  case title
  case contentMode = "content_mode"
  case costTier = "cost_tier"
  case wordTarget = "word_target"
  case brief
  case premise
  case themes
  case theme
  case endingQuestion = "ending_question"
  case ending
  case readerPromise = "reader_promise"
  case protagonist
  case opposition
  case writingStyle = "writing_style"
  case archived
  case autoKeep = "auto_keep"
}

public enum VolumeField: String, CaseIterable {
  case ordinal
  case title
  case objective
  case body
  case goalMet = "goal_met"
}

public enum MilestoneField: String, CaseIterable {
  case label
  case subject
  case kind
}

public enum ThreadField: String, CaseIterable {
  case summary
  case openedChapter = "opened_chapter"
  case status
  case payoffWindow = "payoff_window"
  case payoffMilestone = "payoff_milestone"
  case payoffVolume = "payoff_volume"
  case dormant
}

public enum MysteryField: String, CaseIterable {
  case question
  case openedChapter = "opened_chapter"
  case status
  case truthFact = "truth_fact"
  case payoffWindow = "payoff_window"
  case payoffMilestone = "payoff_milestone"
  case payoffVolume = "payoff_volume"
  case dormant
}

public enum SecretField: String, CaseIterable {
  case text
  case subjects
  case constraintNote = "constraint_note"
  case writerNote = "writer_note"
  case cluesAndTerms = "clues_and_terms"
  case revealChapter = "reveal_chapter"
  case unlock
  case source
}

public enum EntityField: String, CaseIterable {
  case type
  case name
  case attributes
  case significance
  case status
  case origin
  case notes
  case motivation
  case body
  case appearance
  case wikiVisibility = "wiki_visibility"
  case age
}

public enum ImageField: String, CaseIterable {
  case role
  case entity
  case chapter
  case blob
  case contentType = "content_type"
  case byteCount = "byte_count"
  case caption
  case position
}

public enum CharacterKnowledgeField: String, CaseIterable {
  case reveal
}

public enum FinalChapterField: String, CaseIterable, Sendable {
  case canon
  case summary
}

public enum DraftMark: String, CaseIterable, Sendable {
  case approved
}

public enum ChapterPlanMark: String, CaseIterable, Sendable {
  case finalized
}

enum WordTargetMember: String, CaseIterable {
  case min
  case max
}

enum PromiseStatusMember: String, CaseIterable {
  case state
  case chapter
}

enum CluesAndTermsMember: String, CaseIterable {
  case clues
  case terms
}

enum ManualRevealMember: String, CaseIterable {
  case chapter
  case note
}

// Written in one set when the chapter is committed, so what was bound and what was produced always come from one device.
enum FinalChapterCanonMember: String, CaseIterable {
  case draftRevision = "draft_revision"
  case planRevision = "plan_revision"
  case approval
  case title
  case body
  case summary
  case note
  case generator
  case isolated
  case volume
  case contract
  // The secret keys this chapter disclosed to readers, frozen at finalize; null when not recorded.
  case disclosed
  // The finalize review the commit applied; null when the chapter was committed without one.
  case review
  // The (fact, entity) pairs the finalizing device committed to the knowledge ledger; null when not recorded, so readers recompute.
  case knowledge
}

enum CanonReviewMember: String, CaseIterable {
  case id
  case kept
  case unreached
}

enum CanonContractMember: String, CaseIterable {
  case pov
  case learns
  case claimedMilestones = "claimed_milestones"
  case isEnding = "is_ending"
}

enum CanonLearnMember: String, CaseIterable {
  case entity
  case fact
}

public enum ApprovalMember: String, CaseIterable, Sendable {
  case novel
  case chapter
  case kind
  case draftRevision = "draft_revision"
  case planRevision = "plan_revision"
  case planTermsDigest = "plan_terms_digest"
  case upstreamDigest = "upstream_digest"
}

public enum ApprovalKind: String, CaseIterable, Sendable {
  case standard
  case asWritten = "as_written"
}

public enum NotebookEntryMember: String, CaseIterable, Sendable {
  case novel
  case kind
  case topic
  case statement
  case why
  case rejectedAlternatives = "rejected_alternatives"
  case writerLine = "writer_line"
  case decidedBy = "decided_by"
  case stepKey = "step_key"
  case payload
  case links
  case supersedes
  case idea
  case rejectionScope = "rejection_scope"
  case rejectionAnchor = "rejection_anchor"
}

public enum NotebookWithdrawalMember: String, CaseIterable, Sendable {
  case novel
  case entry
  case reason
}

public enum ChatSessionField: String, CaseIterable, Sendable {
  case novel
  case title
  case autoTitle = "auto_title"
  case mode
  case status
}

public enum ChatSessionMode: String, CaseIterable, Sendable {
  case manual
  case auto
}

public enum ChatSessionStatus: String, CaseIterable, Sendable {
  case active
  case archived
}

public enum ChatRole: String, CaseIterable, Sendable {
  case user
  case assistant
}

public enum ChatMessageMember: String, CaseIterable, Sendable {
  case novel
  case session
  case role
  case content
  case contexts
  // The reply whose question card this message answers.
  case answers
  case seen
  case pace
  case deeper
  case contentMode = "content_mode"
  case justDiscussing = "just_discussing"
  case proseEdits = "prose_edits"
  case tokens
  case question
  case trace
  case modelCalls = "model_calls"
  case appliedProposal = "applied_proposal"
  case cardProposal = "card_proposal"
  case applyNote = "apply_note"
  case held
}

public enum ChatSummaryMember: String, CaseIterable, Sendable {
  case novel
  case session
  case covered
  case text
  case contentMode = "content_mode"
}

public enum ProposalField: String, CaseIterable, Sendable {
  case card
  case decision
  case applied
}

public enum ProposalDecision: String, CaseIterable, Sendable {
  case pending
  case superseded
  case discarded
  case applied
}

public enum ProposalCardMember: String, CaseIterable, Sendable {
  case novel
  case session
  case message
  case kind
  case summary
  case changeSet = "change_set"
  case baseline
  case warnings
  case diagnostics
  case supersedes
  case run
}

public enum ProposalAppliedMember: String, CaseIterable, Sendable {
  case selected
  case postState = "post_state"
  case sources
  case automatic
}

/// An apply writes a change record only for each index it selected; an index of an applied proposal with no record reads as declined, so concurrent applies
/// of different selections record the union of what was really applied. Undo, redo and revert are guarded by each change's own `undo`, never by the
/// proposal's `applied`, which is the first applier's provenance only.
public enum ProposalChangeField: String, CaseIterable, Sendable {
  case status
  case undo
  case undoneState = "undone_state"
  case result
}

public enum ProposalChangeStatus: String, CaseIterable, Sendable {
  case applied
  case pending
  case failed
  case reverted
}

public enum ProposalChangeUndoMember: String, CaseIterable, Sendable {
  case inverse
  case priorState = "prior_state"
  case postState = "post_state"
}

public enum ProposalChangeResultMember: String, CaseIterable, Sendable {
  case error
  case note
  case result
}

public enum ChapterReviewMember: String, CaseIterable, Sendable {
  case novel
  case chapter
  case kind
  case draftRevision = "draft_revision"
  case bodyHash = "body_hash"
  case disposition
  case verdict
  case findings
  case isolated
  case note
  case checked
  case generationPass = "generation_pass"
  case job
  case attempt
  case calls
}

public enum ChapterReviewKind: String, CaseIterable, Sendable {
  case judge
  case editorial
  case mechanics
  case readability
}

public enum ChapterReviewDisposition: String, CaseIterable, Sendable {
  case clear
  case issues
  case blocking
  case failed
}

public enum ReviewFindingSeverity: String, CaseIterable, Sendable {
  case blocking
  case warning
  case note
}

public enum ReviewFindingCategory: String, CaseIterable, Sendable {
  case continuity
  case brief
  case ending
  case knowledge
  case readability
  case mechanics
  case editorial
  case proofreading
}

public enum ReviewFindingMember: String, CaseIterable, Sendable {
  case id
  case severity
  case category
  case text
  case evidence
  case fingerprint
}

public enum ReviewRemedyField: String, CaseIterable, Sendable {
  case remedy
}

public enum ReviewRemedyMember: String, CaseIterable, Sendable {
  case action
  case fingerprint
  case reason
}

public enum ReviewRemedyAction: String, CaseIterable, Sendable {
  case dismissed
  case fixingMyself = "fixing_myself"
  case overridden
}

public enum FinalizeCategory: String, CaseIterable, Sendable {
  case entity
  case appearance
  case characterState = "character_state"
  case relationship
  case promise
  case knowledge
  case milestone
  case summary
}

public enum FinalizeTriage: String, CaseIterable, Sendable {
  case consequential
  case routine
}

public enum FinalizeBasis: String, CaseIterable, Sendable {
  case observed
  case inferred
}

public enum FinalizeDecision: String, CaseIterable, Sendable {
  case kept
  case edited
  case skipped
}

public enum FinalizeFlag: String, CaseIterable, Sendable {
  case missedMilestone = "missed_milestone"
  case unclaimedMilestone = "unclaimed_milestone"
  case unplannedDisclosure = "unplanned_disclosure"
  case renamedRecord = "renamed_record"
  case reopenedPromise = "reopened_promise"
}

public enum FinalizeReviewMember: String, CaseIterable, Sendable {
  case novel
  case chapter
  case draftRevision = "draft_revision"
  case sourceHash = "source_hash"
  case planHash = "plan_hash"
  case isolated
  case job
  case attempt
  case items
}

public enum FinalizeReviewItemMember: String, CaseIterable, Sendable {
  case key
  case position
  case category
  case triage
  case basis
  case subject
  case claim
  case evidence
  case proposed
  case flag
  case dependents
  case autoDecision = "auto_decision"
}

public enum FinalizeDecisionField: String, CaseIterable, Sendable {
  case decision
}

public enum FinalizeDecisionMember: String, CaseIterable, Sendable {
  case decision
  case proposalDigest = "proposal_digest"
  case edit
  case reason
  case auto
}

// The `origin` of a job a Novel Forge chat or card requested.
public enum NovelJobOriginMember: String, CaseIterable, Sendable {
  case session
  case message
  case proposal
  case opIndex = "op_index"
}

public enum RefreshReportMember: String, CaseIterable, Sendable {
  case novel
  case chapter
  case canonDigest = "canon_digest"
  case findings
  case checked
  case copy
  case proposal
  case attempt
}
