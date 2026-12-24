import FolioCore
import Foundation
import ShadowDesignSystem
import SwiftUI
import Testing

@testable import Folio

@Suite("Search choices", TestTimeLimit.quick)
struct SearchChoicesTests {
  @Test func shouldCountTodayAmongTheDays() throws {
    let today = try #require(CivilDate("2026-03-09"))
    let zone = try #require(TimeZone(identifier: "America/New_York"))
    let midnight = Int64(today.date(in: zone).timeIntervalSince1970 * 1000)
    #expect(SearchChoices.Age.any.start(today: today, in: zone) == nil)
    #expect(SearchChoices.Age.today.start(today: today, in: zone) == midnight)
    // The clocks went forward on the eighth, so the week is an hour short.
    #expect(SearchChoices.Age.week.start(today: today, in: zone) == midnight - (6 * 24 - 1) * 3_600_000)
  }

  @Test func shouldAskOnlyForWhatIsSet() throws {
    let today = try #require(CivilDate("2026-03-09"))
    var choices = SearchChoices()
    #expect(!choices.hasFilters && choices.query(" ", today: today, in: .gmt).isEmpty)
    choices.toggle(tag: "Work")
    choices.titlesOnly = true
    let query = choices.query("plan", today: today, in: .gmt)
    #expect(choices.hasFilters && query.filters.tags == ["Work"] && query.filters.titlesOnly && query.filters.trash == .without)
    choices.toggle(tag: "Work")
    choices.clearFilters()
    #expect(!choices.hasFilters)
  }

  @Test func shouldTakeEveryKindAtOnceForNoKind() throws {
    let today = try #require(CivilDate("2026-03-09"))
    var choices = SearchChoices()
    for type in SearchType.allCases { choices.toggle(type) }
    #expect(choices.query("plan", today: today, in: .gmt).filters.types.isEmpty)
    choices.toggle(.database)
    #expect(!choices.types.contains(.database) && choices.types.count == SearchType.allCases.count - 1)
  }

  @Test func shouldPutATipAfterWhatIsTyped() {
    #expect(SearchTip.tag.added(to: "") == "tag:")
    #expect(SearchTip.title.added(to: "plan") == "plan in:title ")
    #expect(SearchTip.without.added(to: "plan ") == "plan -")
  }

  @Test func shouldKeepTheLastSearchesOnceEach() {
    #expect(RecentSearches.adding("  ", to: ["plan"]) == ["plan"])
    #expect(RecentSearches.adding(" Café", to: ["plan", "cafe"]) == ["Café", "plan"])
    let many = (0..<RecentSearches.limit).map(String.init)
    #expect(RecentSearches.adding("new", to: many) == ["new"] + many.dropLast())
  }

  @Test func shouldMarkWhatWasFoundAndNothingOutsideTheText() {
    let marked = MatchText.attributed("Plan 🚀 plans", [5..<7, 8..<12, 10..<40])
    let words = marked.runs.filter { $0.inlinePresentationIntent == .stronglyEmphasized }.map { String(marked[$0.range].characters) }
    #expect(words.joined() == "🚀plans")
    #expect(String(marked.characters) == "Plan 🚀 plans")
  }

  @Test func shouldKeepSearchIdsUnderTheirArea() {
    let fixed = SearchAccessibilityID.fixed
    #expect(fixed.allSatisfy { $0.hasPrefix("folio.search.") && $0.split(separator: ".").count >= 4 })
    #expect(Set(fixed).count == fixed.count)
  }
}
