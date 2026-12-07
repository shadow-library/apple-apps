import Foundation
import ShadowCore
import ShadowStore
import Testing

@testable import MemoirCore

@Suite("Trip planning", TestTimeLimit.quick)
struct TripPlanningTests {
  private typealias F = BudgetStandingsFixture

  private static let inr = MoneyReadsFixture.currency("INR")
  private static let aed = MoneyReadsFixture.currency("AED")

  private static func trip(_ number: Int, _ currency: CurrencyCode, from: String, through: String) -> BudgetRecord {
    F.trip(number, currency, limitMinor: 5_000_000, from: from, through: through)
  }

  private static func standings(budgets: [BudgetRecord], expenses: [ExpenseRecord] = []) throws -> BudgetStandings {
    try F.standings(F.book(budgets: [F.home()] + budgets, expenses: expenses))
  }

  private static func suggestion(_ standings: BudgetStandings, _ currency: CurrencyCode = inr, from: String = "2026-11-22", through: String = "2026-11-28")
    -> TripLimitSuggestion?
  {
    TripPlanning.suggestion(standings, currency: currency, from: MoneyReadsFixture.date(from), through: MoneyReadsFixture.date(through))
  }

  @Test func shouldSuggestTheLastTripsDailySpendTimesTheNewTripsDays() throws {
    let goa = Self.trip(3, Self.inr, from: "2026-10-01", through: "2026-10-04")
    let standings = try Self.standings(
      budgets: [goa], expenses: [F.expense(1, 600_000, Self.inr, on: "2026-10-01"), F.expense(2, 434_000, Self.inr, on: "2026-10-03")])
    let suggestion = try #require(Self.suggestion(standings))
    #expect(suggestion.trip.id == goa.id)
    #expect(suggestion.dailyMinor == 258_500, "₹10,340.00 over the trip's four days")
    #expect(suggestion.days == 7)
    #expect(suggestion.limitMinor == 1_809_500, "₹2,585.00 a day for seven days")
    #expect(Self.suggestion(standings, through: "2026-11-23")?.limitMinor == 517_000, "the suggestion follows the dates")
    #expect(Self.suggestion(standings, from: "2026-11-23", through: "2026-11-22") == nil, "dates that end before they start suggest nothing")
  }

  @Test func shouldLearnFromTheMostRecentEndedTripInTheSameCurrencyThatSpent() throws {
    let older = Self.trip(3, Self.inr, from: "2026-08-01", through: "2026-08-02")
    let newer = Self.trip(4, Self.inr, from: "2026-10-01", through: "2026-10-05")
    let empty = Self.trip(5, Self.inr, from: "2026-10-20", through: "2026-10-22")
    let dirhams = Self.trip(6, Self.aed, from: "2026-11-01", through: "2026-11-02")
    let running = Self.trip(7, Self.inr, from: "2026-11-20", through: "2026-11-24")
    let expenses = [
      F.expense(1, 100_000, Self.inr, on: "2026-08-01"), F.expense(2, 500_000, Self.inr, on: "2026-10-02"), F.expense(3, 9_000, Self.aed, on: "2026-11-01"),
      F.expense(4, 900_000, Self.inr, on: "2026-11-20"),
    ]
    let standings = try Self.standings(budgets: [older, newer, empty, dirhams, running], expenses: expenses)

    let suggestion = try #require(Self.suggestion(standings))
    #expect(suggestion.trip.id == newer.id, "a trip that spent nothing and the one under way teach nothing")
    #expect(suggestion.dailyMinor == 100_000)
    #expect(Self.suggestion(standings, Self.aed)?.dailyMinor == 4_500)
    #expect(Self.suggestion(standings, F.eur) == nil, "no earlier trip in the currency, no hint")
  }

  @Test func shouldSuggestNothingPastTheLargestLimitABudgetMayHold() throws {
    let costly = Self.trip(3, Self.inr, from: "2026-10-01", through: "2026-10-01")
    let standings = try Self.standings(budgets: [costly], expenses: [F.expense(1, 900_000_000_000, Self.inr, on: "2026-10-01")])
    #expect(Self.suggestion(standings, through: "2026-11-22") != nil)
    #expect(Self.suggestion(standings, through: "2026-12-31") == nil)
  }

  @Test func shouldOfferPlanningOnlyWhileNoTripIsUnderWayOrWithinThirtyDays() throws {
    #expect(TripPlanning.offers(try Self.standings(budgets: [])))
    #expect(TripPlanning.offers(try Self.standings(budgets: [Self.trip(3, Self.inr, from: "2026-10-01", through: "2026-10-04")])), "an ended trip plans nothing")
    #expect(!TripPlanning.offers(try Self.standings(budgets: [Self.trip(3, Self.inr, from: "2026-11-20", through: "2026-11-25")])))
    #expect(!TripPlanning.offers(try Self.standings(budgets: [Self.trip(3, Self.inr, from: "2026-12-21", through: "2026-12-25")])), "30 days away")
    #expect(TripPlanning.offers(try Self.standings(budgets: [Self.trip(3, Self.inr, from: "2026-12-22", through: "2026-12-25")])), "31 days away")
  }

  @Test func shouldStartANewTripTomorrowForAWeekAwayFromTheUsualCurrency() throws {
    #expect(TripPlanning.defaultDates(today: F.today) == DateSpan(start: MoneyReadsFixture.date("2026-11-22"), end: MoneyReadsFixture.date("2026-11-28")))
    let budgets = Budgets(MemoirListing(entries: [], unreadable: 0), settings: nil)
    let inDubai = ExpenseDefaults(
      home: Self.inr, budgets: budgets, expenses: [F.expense(1, 100, Self.aed, on: "2026-11-20"), F.expense(2, 100, Self.aed, on: "2026-11-19")])
    #expect(TripPlanning.currency(inDubai, today: F.today, offered: [Self.inr, Self.aed]) == Self.inr, "living on dirhams, a trip starts in rupees")
    let atHome = ExpenseDefaults(home: Self.inr, budgets: budgets, expenses: [])
    #expect(TripPlanning.currency(atHome, today: F.today, offered: [Self.inr, Self.aed]) == Self.aed, "with nothing recent, home is the usual currency")
    #expect(TripPlanning.currency(atHome, today: F.today, offered: [Self.inr]) == Self.inr, "home when it is all there is")
  }

  @Test func shouldGiveTheDailyAverageSoFarOfATripUnderWay() throws {
    let running = Self.trip(3, Self.inr, from: "2026-11-19", through: "2026-11-25")
    let upcoming = Self.trip(4, Self.inr, from: "2026-11-27", through: "2026-11-29")
    let standings = try Self.standings(budgets: [running, upcoming], expenses: [F.expense(1, 100_000, Self.inr, on: "2026-11-19")])
    let standing = try #require(standings.standing(of: running.id))
    #expect(standing.phase.daysLeft == 5)
    #expect(standing.dailyAverageMinor == 33_333, "₹1,000.00 over the three days so far, today included")
    #expect(standings.standing(of: upcoming.id)?.dailyAverageMinor == nil)
  }
}
