import Foundation
import ShadowCore
import ShadowStore
import Testing

@testable import AccrueCore

@Suite("Budget standings", TestTimeLimit.standard)
struct BudgetStandingsTests {
  private typealias F = BudgetStandingsFixture

  private static func spending(_ minor: Int64, on today: String = "2026-11-21") throws -> BudgetPeriodStanding {
    try F.main(F.book(expenses: [F.expense(1, minor, on: "2026-11-01")]), today: MoneyReadsFixture.date(today))
  }

  @Test func shouldReadEveryPaceStateAtItsBoundaries() throws {
    let cases: [(spent: Int64, today: String, pace: BudgetPace)] = [
      (70_000, "2026-11-21", .onTrack),
      (70_001, "2026-11-21", .atRisk(.projectedOver)),
      (79_999, "2026-11-30", .onTrack),
      (80_000, "2026-11-30", .atRisk(.mostlySpent)),
      (100_000, "2026-11-21", .atRisk(.mostlySpent)),
      (100_001, "2026-11-21", .over(byMinor: 1)),
    ]
    for item in cases {
      #expect(try Self.spending(item.spent, on: item.today).pace == item.pace, "\(item.spent) by \(item.today)")
    }
    let projected = try Self.spending(70_001)
    #expect(projected.projectedMinor == 100_001, "70,001 over 21 of 30 days ends at 100,001.43")
    #expect(projected.leftMinor == 29_999)
  }

  @Test func shouldSpreadWhatIsLeftOverTheDaysLeftAndStopOnceOver() throws {
    #expect(try Self.spending(70_000).safePerDayMinor == 3_000, "30,000 over the 10 days left, today included")
    #expect(try Self.spending(70_001).safePerDayMinor == 2_999, "rounded down, so spending it never goes over")
    #expect(try Self.spending(79_999, on: "2026-11-30").safePerDayMinor == 20_001, "the last day holds everything left")
    #expect(try Self.spending(100_000).safePerDayMinor == 0)
    #expect(try Self.spending(100_001).safePerDayMinor == nil)
    let standing = try Self.spending(0)
    #expect(standing.phase == .current(daysElapsed: 21, daysLeft: 10))
    #expect(standing.period.span == DateSpan.month(of: F.today))
  }

  @Test func shouldStandABudgetWithoutALimitApart() throws {
    let main = try F.main(F.book(budgets: [F.main(limitMinor: nil)], expenses: [F.expense(1, 4_000, on: "2026-11-02")]))
    #expect(main.pace == .noLimit)
    #expect(main.limitMinor == nil && main.leftMinor == nil && main.safePerDayMinor == nil)
    #expect(main.spend.spentMinor == 4_000)
    #expect(main.oneOff == .unavailable)
    #expect(main.history?.typical == .calibrating(completeMonths: 0))

    let zero = try F.main(F.book(budgets: [F.main(limitMinor: 0)]))
    #expect(zero.pace == .onTrack, "nothing spent against a zero limit")
  }

  @Test func shouldStandATripBeforeDuringAndAfterItsDates() throws {
    let trip = F.trip(2, F.usd, limitMinor: 50_000, from: "2026-12-01", through: "2026-12-10")
    let book = F.book(
      budgets: [F.main(), trip], expenses: [F.expense(1, 1_000, F.usd, on: "2026-12-02")])

    let upcoming = try #require(try F.standings(book).standing(of: trip.id))
    #expect(upcoming.phase == .upcoming(startsInDays: 10))
    #expect(upcoming.spend.spentMinor == 1_000, "an expense dated inside the trip counts before it starts")
    #expect(upcoming.safePerDayMinor == 4_900, "what is left over the whole trip")
    #expect(upcoming.projectedMinor == nil && upcoming.pace == .onTrack)
    #expect(upcoming.history == nil)
    #expect(upcoming.oneOff == .limitShare(5_000), "a trip never has a typical month")

    let active = try #require(try F.standings(book, today: MoneyReadsFixture.date("2026-12-03")).standing(of: trip.id))
    #expect(active.phase == .current(daysElapsed: 3, daysLeft: 8))
    #expect(active.safePerDayMinor == 6_125)

    let ended = try #require(try F.standings(book, today: MoneyReadsFixture.date("2026-12-15")).standing(of: trip.id))
    #expect(ended.phase == .ended)
    #expect(ended.safePerDayMinor == nil)
    #expect(ended.projectedMinor == 1_000)
  }

  /// Aug 30,000; Sep 50,000 plus 1,000 logged before its close and 500 after; Oct 40,000 plus 2,000 logged within the grace and 5,000 back-dated after it.
  private static func history(
    closes: [PeriodCloseKey: PeriodClose] = [:], timeZone: String? = nil, createdOn: String = "2026-07-15"
  ) -> BudgetBook {
    var settings = AccountSettingsRecord()
    settings.timeZone = timeZone
    return F.book(
      budgets: [F.main(createdOn: createdOn)],
      expenses: [
        F.expense(1, 30_000, on: "2026-08-10"), F.expense(2, 50_000, on: "2026-09-10"), F.expense(3, 1_000, on: "2026-09-28", loggedOn: "2026-10-05"),
        F.expense(4, 500, on: "2026-09-29", loggedOn: "2026-10-07"), F.expense(5, 40_000, on: "2026-10-10"),
        F.expense(6, 2_000, on: "2026-10-31", loggedOn: "2026-11-03"), F.expense(7, 5_000, on: "2026-10-20", loggedOn: "2026-11-10"),
        F.expense(8, 9_000, on: "2026-07-20"),
      ], closes: closes, settings: settings)
  }

  private static let september = PeriodCloseKey(budget: MoneyReadsFixture.mainID, periodStart: MoneyReadsFixture.date("2026-09-01"))

  private static func close(spentMinor: Int64, limitMinor: Int64, medianExpenseMinor: Int64) -> PeriodClose {
    PeriodClose(
      depositedMinor: 0, currency: F.eur, closedOn: MoneyReadsFixture.date("2026-10-06"), spentMinor: spentMinor, limitMinor: limitMinor,
      medianExpenseMinor: medianExpenseMinor)
  }

  @Test func shouldTakeTheTypicalMonthFromExpensesLoggedBeforeEachMonthsCutoff() throws {
    let history = try #require(try F.main(Self.history()).history)
    #expect(history.months.map(\.period.start.isoString) == ["2026-08-01", "2026-09-01", "2026-10-01"], "July, when the budget was created, is partial")
    #expect(history.months.map(\.spentMinor) == [30_000, 50_000, 42_000], "logged after the grace: left out")
    #expect(history.months.allSatisfy { !$0.isClosed })
    #expect(Self.cutoff(history.months[2]) == MoneyReadsFixture.millis(MoneyReadsFixture.date("2026-11-04"), hour: 0), "the end of its third grace day")
    #expect(history.months.map(\.medianExpenseMinor) == [30_000, 50_000, 21_000], "each month's own median, halves up")
    #expect(history.typical == .known(monthMinor: 42_000, singleExpenseMinor: 30_000), "the median of the months' medians")

    let zoned = try #require(try F.main(Self.history(timeZone: "Pacific/Auckland")).history)
    #expect(zoned.months.last?.spentMinor == 40_000, "the grace ends at midnight in the account's zone, 11:00 UTC on Nov 3")
  }

  private static func cutoff(_ month: RecordedMonth) -> Int64? {
    guard case .logged(let cutoff, _) = month.source else { return nil }
    return cutoff
  }

  @Test func shouldTakeAClosedMonthsSpendingAndLimitFromItsClose() throws {
    let close = Self.close(spentMinor: 45_000, limitMinor: 90_000, medianExpenseMinor: 20_000)
    let history = try #require(try F.main(Self.history(closes: [Self.september: close])).history)
    #expect(history.months[1].source == .close(close))
    #expect(history.months.map(\.isClosed) == [false, true, false])
    #expect(history.months.map(\.spentMinor) == [30_000, 45_000, 42_000], "what the expenses now add up to never replaces what the close judged")
    #expect(history.months.map(\.limitMinor) == [100_000, 90_000, 100_000])
    #expect(history.typical == .known(monthMinor: 42_000, singleExpenseMinor: 21_000), "medians 30,000, 20,000 from the close, 21,000")
  }

  @Test func shouldKeepAClosedMonthsMedianExpenseWhateverIsEditedAfterItsClose() throws {
    let close = Self.close(spentMinor: 51_000, limitMinor: 100_000, medianExpenseMinor: 25_500)
    let august = F.expense(1, 30_000, on: "2026-08-10")
    let october = [F.expense(5, 40_000, on: "2026-10-10"), F.expense(6, 2_000, on: "2026-10-31", loggedOn: "2026-11-03")]
    let asClosed = [august, F.expense(2, 50_000, on: "2026-09-10"), F.expense(3, 1_000, on: "2026-09-28", loggedOn: "2026-10-03")] + october
    let edited = [august, F.expense(3, 0, on: "2026-09-28", loggedOn: "2026-10-03"), F.expense(9, 100, on: "2026-09-15", budget: MoneyReadsFixture.mainID)] + october
    let main = [F.main(createdOn: "2026-07-15")]
    let before = try F.main(F.book(budgets: main, expenses: asClosed, closes: [Self.september: close]))
    let after = try F.main(F.book(budgets: main, expenses: edited, closes: [Self.september: close]))
    #expect(before.oneOff == .typicalExpense(255_000))
    #expect(after.oneOff == before.oneOff, "deleting the 50,000, refunding the 1,000 and moving in a 100 leave the closed month's median as closed")
    let unfrozen = try F.main(F.book(budgets: main, expenses: edited))
    #expect(unfrozen.oneOff == .typicalExpense(210_000), "without the close the edits would lower the threshold")
  }

  @Test func shouldCalibrateUntilTwoCompleteMonths() throws {
    let one = try F.main(Self.history(createdOn: "2026-09-10"))
    #expect(one.history?.months.count == 1)
    #expect(one.history?.typical == .calibrating(completeMonths: 1))
    #expect(one.oneOff == .limitShare(10_000), "10% of the limit while calibrating")

    let two = try F.main(Self.history(createdOn: "2026-09-01"))
    #expect(two.history?.typical == .known(monthMinor: 46_000, singleExpenseMinor: 35_500), "created on the first, September counts whole")

    let none = try F.main(Self.history(createdOn: "2026-11-05"))
    #expect(none.history?.typical == .calibrating(completeMonths: 0))
  }

  @Test func shouldPreferTheOwnersOneOffThresholdThenTheTypicalExpenseThenTheLimit() throws {
    let owner = try F.main(F.book(budgets: [F.main(createdOn: "2026-07-15", oneOffFromMinor: 7_777)], expenses: Self.history().assignments.expenses))
    #expect(owner.oneOff == .owner(7_777))
    #expect(try F.main(Self.history()).oneOff == .typicalExpense(300_000), "ten times the median of the monthly medians 30,000, 50,000 and 21,000")
    let quiet = try F.main(F.book(budgets: [F.main(createdOn: "2026-07-15")]))
    #expect(quiet.history?.typical == .known(monthMinor: 0, singleExpenseMinor: nil))
    #expect(quiet.oneOff == .limitShare(10_000), "no expense to take a median of")
    #expect(quiet.oneOff.minor == 10_000)
  }

  @Test func shouldReadTheHistoryBeforeAnyPeriodForACloseToJudge() throws {
    let book = Self.history()
    let main = try F.main(book).budget
    let october = try #require(main.period(containing: MoneyReadsFixture.date("2026-10-15")))
    let history = try #require(book.history(of: main, before: october, today: F.today))
    #expect(history.months.map(\.period.start.isoString) == ["2026-08-01", "2026-09-01"], "a month never judges itself")
    #expect(book.oneOffThreshold(of: main, on: MoneyReadsFixture.date("2026-10-15"), today: F.today) == .typicalExpense(400_000))
  }

  @Test func shouldJudgeAFutureDatedExpenseOnlyByWhatHoldsToday() throws {
    let december = MoneyReadsFixture.date("2026-12-15")
    let book = Self.history()
    let main = try F.main(book).budget
    #expect(book.oneOffThreshold(of: main, on: december, today: F.today) == .typicalExpense(300_000), "November has not ended, so it is not a month yet")
    #expect(book.history(of: main, before: try #require(main.period(containing: december)), today: F.today)?.months.last?.period.start.isoString == "2026-10-01")

    var staged = F.main(createdOn: "2026-07-15", oneOffFromMinor: 50_000)
    staged.stagedOneOff = StagedAmount(amountMinor: 20_000, from: MoneyReadsFixture.date("2026-12-01"))
    let lowering = F.book(budgets: [staged])
    let owner = try F.main(lowering).budget
    #expect(lowering.oneOffThreshold(of: owner, on: december, today: F.today) == .owner(50_000), "a staged lowering waits for its day, whatever the expense's date")
  }

  @Test func shouldMeasureThePeriodAgainstTheLimitOfItsLastDayAndShowAStagedChange() throws {
    var raised = F.main(limitMinor: 100_000)
    raised.stagedLimit = StagedAmount(amountMinor: 150_000, from: MoneyReadsFixture.date("2026-12-01"))
    let staged = try F.main(F.book(budgets: [raised]))
    #expect(staged.limitMinor == 100_000)
    #expect(staged.pendingLimit == raised.stagedLimit)

    var lowered = F.main(limitMinor: 100_000)
    lowered.stagedLimit = StagedAmount(amountMinor: 60_000, from: MoneyReadsFixture.date("2026-11-01"))
    let applied = try F.main(F.book(budgets: [lowered]))
    #expect(applied.limitMinor == 60_000 && applied.pendingLimit == nil)
  }

  @Test func shouldCountOnlyItsOwnCurrencyAndClampASpendTooLargeToHold() throws {
    let main = try F.main(
      F.book(expenses: [F.expense(1, Int64.max - 10, on: "2026-11-02"), F.expense(2, 5_000, F.usd, on: "2026-11-03"), F.expense(3, 100, on: "2026-11-04")]))
    #expect(main.spend.spentMinor == Int64.max && main.spend.counted == 2)
    #expect(main.pace == .over(byMinor: Int64.max - 100_000))
  }

  @Test func shouldLeaveTheSavingsPartOut() throws {
    let dollars = F.monthly(6, F.usd, limitMinor: nil)
    let standings = try F.standings(
      F.book(
        budgets: [F.main(), dollars],
        expenses: [
          F.expense(1, 10_000, on: "2026-11-02", fromSavingsMinor: 4_000), F.expense(2, 3_000, on: "2026-11-03", fromSavingsMinor: 9_000),
          F.expense(3, 10_000, F.usd, on: "2026-11-04", fromSavingsMinor: 10_000), F.expense(4, 2_000, F.usd, on: "2026-11-06", fromSavingsMinor: 1_000),
        ]))
    #expect(standings.main?.spend == BudgetSpend(spentMinor: 6_000, counted: 1, drewOnSavings: true), "a savings part above the amount is clamped to it")
    #expect(standings.standing(of: dollars.id)?.spend == BudgetSpend(spentMinor: 1_000, counted: 1, drewOnSavings: true))
    #expect(try !F.main(F.book(expenses: [F.expense(1, 10_000, on: "2026-11-02")])).spend.drewOnSavings)
  }

  @Test func shouldLeaveDeletedBudgetsOutWithTheirExpensesAndFollowOverridesInOneCurrency() throws {
    let pounds = F.monthly(3, F.gbp, limitMinor: 50_000)
    let deleted = try F.standings(F.book(budgets: [F.main()], removed: [pounds], expenses: [F.expense(1, 1_000, F.gbp, on: "2026-11-05")]))
    #expect(deleted.budgets.map(\.id) == [MoneyReadsFixture.mainID])
    #expect(deleted.main?.spend == BudgetSpend.none, "pounds never count in euros")

    let trip = F.trip(4, F.eur, limitMinor: 50_000, from: "2026-11-01", through: "2026-11-10")
    let moved = try F.standings(
      F.book(
        budgets: [F.main(), pounds, trip],
        expenses: [
          F.expense(1, 2_000, on: "2026-11-05", budget: MoneyReadsFixture.mainID), F.expense(2, 300, on: "2026-11-06"), F.expense(3, 70, on: "2026-11-12", budget: pounds.id),
        ]))
    #expect(moved.main?.spend.spentMinor == 2_070, "kept out of the trip by its override; an override in pounds is ignored")
    #expect(moved.standing(of: trip.id)?.spend.spentMinor == 300)
    #expect(moved.standing(of: pounds.id)?.spend.spentMinor == 0)
  }

  @Test func shouldStandOnNothingWithoutABudget() throws {
    #expect(try F.standings(F.book(budgets: [], expenses: [F.expense(1, 5_000, on: "2026-11-02")])).budgets.isEmpty)
  }
}
