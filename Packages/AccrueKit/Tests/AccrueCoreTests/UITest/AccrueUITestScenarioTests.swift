import Foundation
import ShadowCore
import ShadowStore
import Testing

@testable import AccrueCore

@Suite("Shadow Accrue UI test scenarios", TestTimeLimit.standard)
struct AccrueUITestScenarioTests {
  private static let everyDayScenario = AccrueUITestScenario.allCases.filter { $0 != .largeVault }

  @Test("should name every scenario as the launch contract spells it, with an anchor in UTC and the account's zone")
  func shouldNameEveryScenario() throws {
    for scenario in AccrueUITestScenario.allCases {
      #expect(scenario.rawValue.wholeMatch(of: /[a-z0-9-]{1,40}/) != nil)
      #expect(scenario.anchorText.hasSuffix("Z"))
      #expect(scenario.anchor.formatted(.iso8601) == scenario.anchorText)
      #expect(scenario.timeZone.identifier == AccrueUITestScenario.timeZoneIdentifier)
      #expect(scenario.clock == (scenario == .dayTurn ? .running : .frozen))
    }
    #expect(AccrueUITestScenario(rawValue: "everything-default") == .everythingDefault)
  }

  @Test("should derive record ids from the scenario's name, apart from every other scenario's")
  func shouldDeriveRecordIDs() {
    let ids = AccrueUITestScenario.allCases.map { $0.recordID(.goal, "bike") }

    #expect(Set(ids).count == ids.count)
    #expect(AccrueUITestScenario.goalReady.recordID(.goal, "bike") == derivedID("com.shadow.library.accruecore.uitest.goal", "goal-ready.bike"))
    #expect(AccrueUITestScenario.goalReady.recordID(.goal, "bike") != AccrueUITestScenario.goalReady.recordID(.budget, "bike"))
  }

  @Test("should write nothing after the anchor", arguments: everyDayScenario.filter { $0 != .fresh })
  func shouldWriteNothingAfterTheAnchor(scenario: AccrueUITestScenario) async throws {
    try await SeededScenario.seed(scenario).expectNothingAfterTheAnchor()
  }

  @Test("should leave a vault that is already set up as it is", arguments: [AccrueUITestScenario.periodDue, .dayTurn])
  func shouldLeaveASetUpVaultAlone(scenario: AccrueUITestScenario) async throws {
    let seeded = try await SeededScenario.seed(scenario)
    let before = try await ScenarioFingerprint.lines(of: seeded.store)

    try await AccrueUITestScenario.everythingDefault.seed(seeded.store)

    #expect(try await ScenarioFingerprint.lines(of: seeded.store) == before)
  }

  @Test("should write nothing for fresh, so onboarding shows")
  func shouldWriteNothingForFresh() async throws {
    let seeded = try await SeededScenario.seed(.fresh)

    #expect(try await !AccrueUITestScenario.isSeeded(seeded.store))
    #expect(try await ScenarioFingerprint.lines(of: seeded.store).isEmpty)
    let settings = try await seeded.store.read { transaction in try AccountSettingsRecord.read(key: .accountSettings, in: transaction) }
    guard case .absent = settings else {
      Issue.record("fresh has no account settings")
      return
    }
  }

  @Test("should set up the euro, Home with its limit and a monthly kroner budget that converts")
  func shouldSetUpEverythingByDefault() async throws {
    let seeded = try await SeededScenario.seed(.everythingDefault)
    let book = try await seeded.store.read { transaction in try MoneyBook.load(from: transaction) }
    let settings = try #require(book.settings)
    let standings = try #require(try await MoneyReads.budgetStandings(in: seeded.store, today: seeded.today))
    let kroner = try #require(standings.standing(of: AccrueUITestScenario.everythingDefault.recordID(.budget, "kroner")))

    #expect(settings.defaultCurrency == UITestContent.euro)
    #expect(settings.timeZone == AccrueUITestScenario.timeZoneIdentifier)
    #expect(standings.homeBudget?.limitMinor == UITestContent.homeLimitMinor)
    #expect(kroner.budget.currency == UITestContent.kroner && kroner.budget.record.period == .monthly && kroner.limitMinor == 400_000)
    #expect(standings.consolidated.limitsPending == .none)
    #expect(try await seeded.closable(at: AccrueUITestScenario.everythingDefault.anchor).isEmpty)
  }

  @Test("should hold five closed months with their deposits, nothing left to close, a trip under way, a partial refund, two goals, two categories and an overdue subscription")
  func shouldHoldTheMoneyHistory() async throws {
    let scenario = AccrueUITestScenario.moneyHistory
    let seeded = try await SeededScenario.seed(scenario)
    try await seeded.expectClosesAgreeWithTheRules()
    let budgets = try await seeded.store.read { transaction in try BudgetBook.load(from: transaction) }
    let closes = budgets.closes.sorted { $0.key.periodStart < $1.key.periodStart }

    #expect(closes.map(\.key.budget) == Array(repeating: HomeBudget.id, count: 5))
    #expect(closes.map { $0.value.depositedMinor > 0 } == [false, false, true, true, true])
    #expect(try await seeded.closable(at: scenario.anchor).isEmpty)

    let standings = try #require(try await MoneyReads.budgetStandings(in: seeded.store, today: seeded.today))
    let trip = try #require(standings.standing(of: scenario.recordID(.budget, "trip")))
    #expect(trip.budget.currency == UITestContent.kroner)
    #expect(trip.spend.spentMinor == 8_500 + 22_000 + 2_400 + 14_500 + 4_800)
    #expect(trip.spend.pending == .none)

    let refunded = scenario.recordID(.expense, "home-2026-06-02")
    let history = try await MoneyReads.history(of: refunded, in: seeded.store)
    #expect(
      history.entries.contains { entry in
        guard case .refunded(let from, let to, _) = entry.action else { return false }
        return from - to == 1_250 && to > 0
      })

    let overview = try #require(try await SavingsReads.overview(in: seeded.store, today: seeded.today))
    #expect(overview.forecasts.map(\.goal) == [scenario.recordID(.goal, "lisbon"), scenario.recordID(.goal, "headphones")])
    #expect(overview.balance.balanceMinor == closes.reduce(0) { $0 + $1.value.depositedMinor })

    let book = try await seeded.store.read { transaction in try MoneyBook.load(from: transaction) }
    #expect(book.essentials.essential(UITestContent.category("pets")) == .byOwner(true))
    #expect(book.essentials.essential(UITestContent.category("hobbies")) == .byOwner(false))

    let subscriptions = try await seeded.store.read { transaction in try SubscriptionRecord.listing(in: transaction) }.entries.map(\.record)
    let ledger = try await seeded.store.read { transaction in try FinanceLedger.load(from: transaction) }.confirmations
    let due = try subscriptions.map { ($0.name, try SubscriptionSchedule(subscription: $0, confirmations: ledger).nextDue) }.sorted { $0.1 < $1.1 }
    #expect(due.map(\.0) == ["Music streaming", "Cloud storage", "Climbing gym"])
    #expect(due.map { $0.1 < seeded.today } == [true, false, false])
  }

  @Test("should leave a goal that is reached, out of its cooling-off and named by an expense, ready to be marked bought")
  func shouldHaveAGoalReadyToBuy() async throws {
    let scenario = AccrueUITestScenario.goalReady
    let seeded = try await SeededScenario.seed(scenario)
    try await seeded.expectClosesAgreeWithTheRules()
    let bike = scenario.recordID(.goal, "bike")
    let overview = try #require(try await SavingsReads.overview(in: seeded.store, today: seeded.today))

    guard case .reached(let buyFrom) = overview.forecast(of: bike)?.state else {
      Issue.record("the goal is reached, not \(String(describing: overview.forecast(of: bike)?.state))")
      return
    }
    #expect(buyFrom <= seeded.today)
    #expect(try await seeded.closable(at: scenario.anchor).isEmpty)
    let book = try await seeded.store.read { transaction in try MoneyBook.load(from: transaction) }
    #expect(book.expenses.filter { $0.goal == bike }.map(\.fromSavingsMinor) == [48_000])

    try await seeded.store.write { transaction in try GoalEdits.markBought(bike, in: &transaction) }
    let goal = try await seeded.store.read { transaction in try SavingsGoalRecord.read(id: bike, in: transaction) }.entry?.record
    #expect(goal?.state == .known(.bought))
  }

  @Test("should leave Home's ended month closable from three days and an hour after it ended, and nothing an hour before the earliest close")
  func shouldLeaveAPeriodDue() async throws {
    let scenario = AccrueUITestScenario.periodDue
    let seeded = try await SeededScenario.seed(scenario)
    try await seeded.expectClosesAgreeWithTheRules()
    let closable = try await seeded.closable(at: scenario.anchor)
    let may = try UITestContent.date(2026, 5, 1)

    #expect(seeded.today == (try UITestContent.date(2026, 6, 4)))
    #expect(closable.map(\.key) == [PeriodCloseKey(budget: HomeBudget.id, periodStart: may)])
    let due = try #require(closable.first)
    #expect(due.outcome == .within)
    #expect(due.deposit.amountMinor > 0)
    #expect(try await seeded.closable(at: scenario.anchor.addingTimeInterval(-2 * 3_600)).isEmpty)
    #expect(try await seeded.store.read { transaction in try BudgetBook.load(from: transaction) }.closes.count == 3)

    let write = try await seeded.store.write { transaction in try BudgetCloses.close(due, in: &transaction) }
    guard case .closed(let close) = write else {
      Issue.record("the period closes, not \(write)")
      return
    }
    #expect(close.depositedMinor == due.deposit.amountMinor)
  }

  @Test("should start ten seconds before midnight on a day with an expense logged")
  func shouldStartBeforeTheDayTurns() async throws {
    let scenario = AccrueUITestScenario.dayTurn
    let seeded = try await SeededScenario.seed(scenario)
    let clock = DayClock(timeZone: scenario.timeZone)
    let anchorMillis = Int64(scenario.anchor.timeIntervalSince1970 * 1000)

    #expect(try clock.localDate(at: anchorMillis) == seeded.today)
    #expect(try clock.localDate(at: anchorMillis + 10_000) == seeded.today.adding(days: 1))
    #expect(try clock.localDate(at: anchorMillis + 9_999) == seeded.today)
    let book = try await seeded.store.read { transaction in try MoneyBook.load(from: transaction) }
    #expect(book.expenses.contains { $0.occurredOn == seeded.today })
  }
}
