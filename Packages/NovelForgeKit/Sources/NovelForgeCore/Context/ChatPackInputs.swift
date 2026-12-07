import ShadowCore

struct ChatPackStory: Codable, Equatable, Sendable {
  var title: String?
  var premise: String?
  var brief: String?
  var themes: [String]
  var theme: String?
  var endingQuestion: String?
  var ending: String?
  var readerPromise: String?
  var protagonistKey: String?
  var opposition: String?
  var authorInstructions: String?
}

struct ChatPackLedgerEntry: Codable, Equatable, Sendable {
  var kind: LedgerEntryKind
  var topic: String
  var statement: String
  var why: String?
  var rejectedAlternatives: [String]
  var writerLine: String?
  var decidedBy: LedgerDecidedBy
  var ideaId: String?
  var rejectionScope: LedgerRejectionScope?
}

struct ChatPackVolume: Codable, Equatable, Sendable {
  var volumeKey: String
  var ordinal: Int
  var title: String?
  var objective: String?
  var state: VolumeState
}

enum ChatPackPromiseKind: String, Codable, Sendable {
  case thread
  case mystery
}

struct ChatPackPromise: Codable, Equatable, Sendable {
  var kind: ChatPackPromiseKind
  var key: String
  var isOpen: Bool
  var text: String?
  var openedChapter: Int?
  var lastAdvancedChapter: Int?
  var payoffWindow: Int?
  var payoffMilestoneKey: String?
  var payoffVolumeKey: String?
  var intentionallyOpen: Bool
}

struct ChatPackEntity: Codable, Equatable, Sendable {
  var entityKey: String
  var name: String
  var type: String
  var isMajor: Bool
}

struct ChatPackPage: Codable, Equatable, Sendable {
  var section: String
  var slug: String
  var frontmatter: [String: JSONValue]?
}

struct ChatPackFact: Codable, Equatable, Sendable {
  var factKey: String
  var disclosedInChapter: Int?
}

struct ChatPackMilestone: Codable, Equatable, Sendable {
  var milestoneKey: String
  var label: String
  var state: MilestoneState
}

struct ChatPackChapter: Codable, Equatable, Sendable {
  var number: Int
  var title: String?
  var summary: String?
  var isolated: Bool
}

struct ChatPackDraft: Codable, Equatable, Sendable {
  var chapter: Int
  var title: String?
  var review: DraftReviewState
  var summary: String?
  var isolated: Bool
  var staleReason: String?
}

struct ChatPackScene: Codable, Equatable, Sendable {
  var summary: String
  var pov: String?
}

struct ChatPackEndingContract: Codable, Equatable, Sendable {
  var hookType: String?
  var emotionalBeat: String?
  var openQuestion: String?
  var handoffState: String?
}

struct ChatPackBrief: Codable, Equatable, Sendable {
  var chapter: Int
  var title: String?
  var chapterPurpose: String?
  var direction: String?
  var body: String
  var pov: String?
  var scenes: [ChatPackScene]
  var endingContract: ChatPackEndingContract?
  var claimedMilestones: [String]
  var contentMode: String?
  var isEnding: Bool
  var guidance: String?
  var revision: String
  var staleReason: String?
  var writeMode: BriefWriteMode
}

struct ChatPackAwaitingAuthor: Codable, Equatable, Sendable {
  struct Asking: Codable, Equatable, Sendable {
    var chapter: Int
    var open: Int
  }

  var continuity: [Int]
  var asking: [Asking]
  var answered: [Int]

  static let none = ChatPackAwaitingAuthor(continuity: [], asking: [], answered: [])
}

struct ChatPackPipeline: Codable, Equatable, Sendable {
  struct Draft: Codable, Equatable, Sendable {
    var chapter: Int
    var review: DraftReviewState
  }

  var storyCurrentChapter: Int
  var drafts: [Draft]
  var staleBriefChapters: [Int]
  var pendingProposals: Int
  var awaiting: ChatPackAwaitingAuthor
}

struct ChatPackChanges: Codable, Equatable, Sendable {
  /// A volume has no revision counter in the vault, so a native one carries none.
  struct Volume: Codable, Equatable, Sendable {
    var volumeKey: String
    var revision: String?
  }

  struct Brief: Codable, Equatable, Sendable {
    var chapter: Int
    var revision: String
  }

  struct Doc: Codable, Equatable, Sendable {
    var section: String
    var slug: String
    var revision: String
  }

  var volumes: [Volume]
  var briefs: [Brief]
  var docs: [Doc]
}

enum ChatPackProgressStatus: String, Codable, Sendable {
  case open
  case answered
  case undecided
  case dismissed
}

struct ChatPackProgressLine: Codable, Equatable, Sendable {
  var status: ChatPackProgressStatus
  var label: String
}

struct ChatPackEndingRow: Codable, Equatable, Sendable {
  var content: String?
  var summary: String?
  var isolated: Bool
}

struct ChatPackEndingDraft: Codable, Equatable, Sendable {
  var body: String?
  var summary: String?
  var isolated: Bool
  var staleReason: String?
}

struct ChatPackInputs: Codable, Equatable, Sendable {
  /// Nil when the novel has no record: the story and progress sections are then left out.
  var story: ChatPackStory?
  var progress: [ChatPackProgressLine]?
  /// The active entries, oldest first, with the rejections whose scope has lapsed already dropped.
  var ledger: [ChatPackLedgerEntry]
  var authorNotes: String?
  var volumes: [ChatPackVolume]
  var promises: [ChatPackPromise]
  var entities: [ChatPackEntity]
  var pages: [ChatPackPage]
  var facts: [ChatPackFact]
  var milestones: [ChatPackMilestone]
  var chapters: [ChatPackChapter]
  var drafts: [ChatPackDraft]
  var plannedChapters: [Int]
  /// The plans of the latest written chapter and of the next one; others are not read.
  var briefs: [ChatPackBrief]
  var latestChapter: ChatPackEndingRow?
  var latestDraft: ChatPackEndingDraft?
  var pipeline: ChatPackPipeline
  var changes: ChatPackChanges
}

extension ChatPackFact {
  /// A fault in the disclosure read model reads as nothing disclosed: the secret stays a secret.
  init(factKey: String, in disclosure: ReaderDisclosure) {
    self.init(factKey: factKey, disclosedInChapter: disclosure.chapter(of: factKey).value.flatMap { $0 })
  }
}

extension ChatPackProgressLine {
  init<ID>(_ item: ProgressItem<ID>) {
    self.init(status: ChatPackProgressStatus(rawValue: item.status.rawValue) ?? .dismissed, label: item.label)
  }
}
