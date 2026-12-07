import Foundation
import MemoirCore
import ShadowDesignSystem
import Testing

@testable import Memoir

@MainActor
@Suite("TodayCopy", TestTimeLimit.standard)
struct TodayCopyTests {
  @Test("should write reschedule counts and caps in the singular for one and the plural otherwise")
  func pluralisesReschedules() {
    for (count, noun) in [(0, "reschedules"), (1, "reschedule"), (2, "reschedules")] {
      #expect(String(localized: "\(count) reschedules used in the last 7 days", table: "Today") == "\(count) \(noun) used in the last 7 days")
    }
    let (one, two, strictness, date) = (1, 2, "Routine", "Dec 3")
    #expect(
      String(
        localized:
          "\(one) moves a week is the cap on \(strictness) quests. Past it a move is recorded as a postpone instead of disappearing, so the history stays honest either way.",
        table: "Today"
      ).hasPrefix("1 move a week is the cap on Routine quests."))
    #expect(
      String(
        localized:
          "\(two) moves a week is the cap on \(strictness) quests. Past it a move is recorded as a postpone instead of disappearing, so the history stays honest either way. The cap frees up for occurrences from \(date).",
        table: "Today"
      ).hasSuffix("from Dec 3."))
  }

  @Test("should word a streak with a plain hyphen")
  func bindsStreakHyphen() {
    #expect(QuestActionCopy.streak(days: 4, unit: .days) == "4-day streak")
    #expect(QuestActionCopy.streak(days: 4, unit: .occurrences) == "4-occurrence streak")
  }

  @Test("should call a missed optional quest not done and any other missed quest missed")
  func namesMissedOptional() {
    #expect(QuestActionCopy.state(.missed, of: .optional) == "Not done")
    #expect(QuestActionCopy.state(.missed, of: .routine) == "Missed")
    #expect(QuestActionCopy.state(.skipped, of: .optional) == "Skipped")
  }

  @Test("should describe what Complete does before anything else")
  func describesComplete() async throws {
    let world = try await TodayTestWorld()
    let walk = try await world.quest("Walk")
    try await world.start()
    defer { world.stop() }
    let row = try await world.row(walk, until: "the quest's row")
    #expect(QuestActionCopy.rule(.complete, for: row) == "Records it as kept and earns its XP. Body gains a point.")
  }

  @Test("should say the goal is met instead of counting past the required days")
  func saysGoalMet() {
    #expect(TodayMoneyCopy.days(covered: 7, required: 5) == "This week: 7 days logged, goal met")
    #expect(TodayMoneyCopy.days(covered: 1, required: 5) == "1 of 5 days this week")
  }

  @Test("should keep the main column at least 420 pt wide beside the rail")
  func sizesTheBesideLayout() {
    #expect(TodayColumnsLayout.besideWidth - Spacing.space5 - ShadowMetrics.inspector == 420)
    #expect(MemoirColumns.fitsBeside(screenWidth: TodayColumnsLayout.besideWidth + 2 * Spacing.space4))
    #expect(!MemoirColumns.fitsBeside(screenWidth: 470), "an iPad in portrait beside its sidebar stacks")
    #expect(MemoirColumns.fitsBeside(screenWidth: nil), "before it is measured")
  }
}
