import Foundation

public enum CosmeticSource: String, RuleKey, Codable {
  case coin
  case achievement
}

public struct OwnedCosmetic: Sendable, Hashable, Codable {
  public let source: CosmeticSource
  public internal(set) var equipped: Bool
}

public struct ProgressionState: Sendable, Hashable, Codable {
  public static let empty = ProgressionState()

  public internal(set) var counters = ProgressCounters.empty
  public internal(set) var lastActiveCountedDate: LocalDate?
  /// Set when a Returner ritual fires and cleared by the next quest completion, which the `returner` title counts.
  public internal(set) var returnerPending = false
  public internal(set) var achievements: [AchievementID: LocalDate] = [:]
  public internal(set) var titles: [TitleID: LocalDate] = [:]
  public internal(set) var cosmetics: [CosmeticID: OwnedCosmetic] = [:]
  public internal(set) var displayedTitle: TitleID?
}
