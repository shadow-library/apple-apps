public enum BriefWriteMode: String, CaseIterable, Codable, Sendable {
  case standard
  case external
}

public enum ContentMode: String, CaseIterable, Codable, Sendable {
  case standard
  case unrestricted
}

public enum EntityType: String, CaseIterable, Codable, Sendable {
  case character
  case faction
  case location
  case powerRule = "power_rule"
  case item
  case concept
}

public enum MilestoneKind: String, CaseIterable, Codable, Sendable {
  case rank
  case event
  case learnedFrom = "learned_from"
  case custom
}

enum PromiseKind: String, CaseIterable, Codable, Sendable {
  case thread
  case mystery
}

enum PromiseOpStatus: String, CaseIterable, Codable, Sendable {
  case open
  case paidOff = "paid_off"
}

enum ValidationScope: String, CaseIterable, Codable, Sendable {
  case novel
  case chapter
}

public enum VolumeState: String, CaseIterable, Codable, Sendable {
  case notStarted = "not_started"
  case active
  case goalMet = "goal_met"
}

public enum ThreadStatus: String, CaseIterable, Codable, Sendable {
  case open
  case closed
  case dropped
}

public enum MysteryStatus: String, CaseIterable, Codable, Sendable {
  case open
  case resolved
  case dropped
}

public enum LedgerEntryKind: String, CaseIterable, Codable, Sendable {
  case decision
  case direction
  case rejected
  case backlog
  case system
}

public enum LedgerDecidedBy: String, CaseIterable, Codable, Sendable {
  case author
  case system
}

public enum LedgerRejectionScope: String, CaseIterable, Codable, Sendable {
  case never
  case notNow = "not_now"
  case notThisVersion = "not_this_version"
}
