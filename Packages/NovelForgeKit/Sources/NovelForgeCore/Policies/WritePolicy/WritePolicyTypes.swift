import ShadowText

enum OpSide: String, Sendable {
  case direct
  case card
}

enum WriteHold: String, CaseIterable, Sendable {
  case none
  case turn
  case writerRead = "writer_read"
}

enum CardReason: String, CaseIterable, Sendable {
  case justDiscussing = "just_discussing"
  case manualMode = "manual_mode"
  case heldForReview = "held_for_review"
  case alwaysCard = "always_card"
  case notAllowlisted = "not_allowlisted"
  case noQuote = "no_quote"
  case quoteNotFound = "quote_not_found"
  case tentative
  case removal
  case novelContent = "novel_content"
  case dependsOnCard = "depends_on_card"
}

enum AlwaysCardRule: String, CaseIterable, Sendable {
  case removal
  case action
  case plan
  case prose
  case plannerOnlyPage = "planner_only_page"
  case replacesStory = "replaces_story"
  case secretTruth = "secret_truth"
  case secretGating = "secret_gating"
  case volumeStructure = "volume_structure"
  case promiseDisposition = "promise_disposition"
  case promiseProgress = "promise_progress"
  case promiseReuse = "promise_reuse"
  case plannerOnlyField = "planner_only_field"
  case notebookDirection = "notebook_direction"
}

public enum OpSource: String, CaseIterable, Sendable {
  case quoted
  case idea
}

enum OpDisposition: Sendable, Equatable {
  case direct(index: Int, source: OpSource)
  case card(index: Int, reason: CardReason, rule: AlwaysCardRule?)

  var index: Int {
    switch self {
    case .direct(let index, _), .card(let index, _, _): index
    }
  }

  var side: OpSide {
    switch self {
    case .direct: .direct
    case .card: .card
    }
  }
}

typealias WritePolicyRecordFields = OrderedJSONObject

struct WritePolicyState: Sendable {
  private let current: [JSString: WritePolicyRecordFields]
  /// Records that exist but this device cannot read: an op that writes or names one is always held for the author, and never counts as creating it.
  private let unreadable: Set<JSString>

  /// A ref listed twice keeps its last fields, as `new Map(entries)` does.
  init(current: [(ref: String, fields: WritePolicyRecordFields)] = [], unreadable: Set<JSString> = []) {
    var records: [JSString: WritePolicyRecordFields] = [:]
    for entry in current { records[JSString(entry.ref)] = entry.fields }
    self.current = records
    self.unreadable = unreadable
  }

  func has(_ ref: String) -> Bool {
    current[JSString(ref)] != nil || unreadable.contains(JSString(ref))
  }

  func touchesUnreadable(_ op: ChangeOp) -> Bool {
    (changeSetRefs([op]) + opReferences(op)).contains { unreadable.contains(JSString($0)) }
  }

  func fields(of ref: String?) -> WritePolicyRecordFields? {
    ref.flatMap { current[JSString($0)] }
  }
}

enum RefinementChatMode: String, CaseIterable, Sendable {
  case manual
  case auto
}

enum IdeaHandling: String, CaseIterable, Sendable {
  case apply
  case card
}

struct WritePolicyInput: Sendable {
  var ops: [ChangeOp]
  var authorMessage: String
  var vocabulary: String?
  var mode: RefinementChatMode
  var ideas: IdeaHandling?
  var justDiscussing: Bool
  var hold: WriteHold
  var state: WritePolicyState

  init(
    ops: [ChangeOp], authorMessage: String, vocabulary: String? = nil, mode: RefinementChatMode, ideas: IdeaHandling? = nil, justDiscussing: Bool = false, hold: WriteHold,
    state: WritePolicyState
  ) {
    self.ops = ops
    self.authorMessage = authorMessage
    self.vocabulary = vocabulary
    self.mode = mode
    self.ideas = ideas
    self.justDiscussing = justDiscussing
    self.hold = hold
    self.state = state
  }
}

struct ChangeSetSplit: Sendable, Equatable {
  let ops: [ChangeOp]
  let direct: [ChangeOp]
  let cards: [ChangeOp]
  let sources: [OpSource]
  let dispositions: [OpDisposition]
  let held: WriteHold
}
