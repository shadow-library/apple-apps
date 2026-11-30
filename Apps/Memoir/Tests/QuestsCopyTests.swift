import Foundation
import MemoirCore
import Testing

@testable import Memoir

@MainActor
@Suite("QuestsCopy", TestTimeLimit.quick)
struct QuestsCopyTests {
  @Test("should call a missed optional quest not done and every other missed quest missed", arguments: Strictness.allCases)
  func wordsAMissedQuestByItsStrictness(strictness: Strictness) {
    let expected = strictness == .optional ? "Not done" : "Missed"
    #expect(QuestsCopy.state(.missed, of: strictness) == expected)
    #expect(QuestsCopy.status(.unrecorded, of: strictness) == expected)
    #expect(QuestsCopy.status(.recorded(.missed), of: strictness) == expected)
  }

  @Test("should word the other states the same for every strictness", arguments: Strictness.allCases)
  func keepsTheOtherStates(strictness: Strictness) {
    for state in [QuestLogState.completed, .partial, .skipped, .late, .postponed, .rescheduled, .recovery] {
      #expect(QuestsCopy.state(state, of: strictness) == QuestsCopy.state(state))
    }
    #expect(QuestsCopy.status(.open, of: strictness) == "Open")
  }

  @Test("should agree with Today on the wording of a missed quest", arguments: Strictness.allCases)
  func agreesWithToday(strictness: Strictness) {
    #expect(QuestsCopy.state(.missed, of: strictness) == QuestActionCopy.state(.missed, of: strictness))
  }

  @Test("should read a streak as one whole segment of the summary")
  func keepsTheStreakWhole() {
    #expect(QuestsCopy.streak(4, unit: .days) == "4-day streak")
    #expect(QuestsCopy.streak(0, unit: .occurrences) == "0-occurrence streak")
  }

  @Test("should agree with the shared predicate for a missed optional quest", arguments: Strictness.allCases)
  func sharesThePredicate(strictness: Strictness) {
    #expect(QuestLogState.missed.readsAsNotDone(for: strictness) == (strictness == .optional))
    #expect(!QuestLogState.skipped.readsAsNotDone(for: strictness))
  }

  @Test("should name the unit of a streak tile without counting it")
  func namesTheStreakUnit() {
    #expect(QuestsCopy.currentStreakLabel(.days) == "Current streak (days)" && QuestsCopy.longestStreakLabel(.occurrences) == "Longest streak (occurrences)")
  }
}
