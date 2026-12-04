import Foundation
import ShadowCore
import ShadowStore
import Testing

@testable import MemoirCore

@Suite("Memoir UI test scenarios", TestTimeLimit.standard)
struct MemoirUITestScenarioTests {
  private static let everyDayScenario = MemoirUITestScenario.allCases.filter { $0 != .largeVault }

  @Test("should name every scenario as the launch contract spells it, with an anchor in UTC and the account's zone")
  func shouldNameEveryScenario() throws {
    for scenario in MemoirUITestScenario.allCases {
      #expect(scenario.rawValue.wholeMatch(of: /[a-z0-9-]{1,40}/) != nil)
      #expect(scenario.anchorText.hasSuffix("Z"))
      #expect(scenario.anchor.formatted(.iso8601) == scenario.anchorText)
      #expect(scenario.timeZone.identifier == MemoirUITestScenario.timeZoneIdentifier)
      #expect(scenario.clock == (scenario == .dayTurn ? .running : .frozen))
    }
    #expect(MemoirUITestScenario(rawValue: "everything-default") == .everythingDefault)
  }

  @Test("should derive record ids from the scenario's name, apart from every other scenario's")
  func shouldDeriveRecordIDs() {
    let ids = MemoirUITestScenario.allCases.map { $0.recordID(.goal, "bike") }

    #expect(Set(ids).count == ids.count)
    #expect(MemoirUITestScenario.goalReady.recordID(.goal, "bike") == derivedID("com.shadow.library.memoircore.uitest.goal", "goal-ready.bike"))
    #expect(MemoirUITestScenario.goalReady.recordID(.goal, "bike") != MemoirUITestScenario.goalReady.recordID(.budget, "bike"))
  }

  @Test("should replay every seeded command as applied, none after the anchor", arguments: everyDayScenario.filter { $0 != .fresh })
  func shouldReplayCleanly(scenario: MemoirUITestScenario) async throws {
    try await SeededScenario.seed(scenario).expectCleanReplay()
  }

  @Test("should leave a vault that is already set up as it is", arguments: [MemoirUITestScenario.periodDue, .dayTurn])
  func shouldLeaveASetUpVaultAlone(scenario: MemoirUITestScenario) async throws {
    let seeded = try await SeededScenario.seed(scenario)
    let before = try await ScenarioFingerprint.lines(of: seeded.stores)

    try await MemoirUITestScenario.everythingDefault.seed(seeded.stores)

    #expect(try await ScenarioFingerprint.lines(of: seeded.stores) == before)
  }

  @Test("should write nothing for fresh, so onboarding shows")
  func shouldWriteNothingForFresh() async throws {
    let seeded = try await SeededScenario.seed(.fresh)

    #expect(try await !MemoirUITestScenario.isSeeded(seeded.stores))
    #expect(try await ScenarioFingerprint.lines(of: seeded.stores).isEmpty)
    let settings = try await seeded.stores.main.read { transaction in try AccountSettingsRecord.read(key: .accountSettings, in: transaction) }
    guard case .absent = settings else {
      Issue.record("fresh has no account settings")
      return
    }
  }

  @Test("should set up every module, the euro, Home with its limit and a monthly kroner budget that converts")
  func shouldSetUpEverythingByDefault() async throws {
    let seeded = try await SeededScenario.seed(.everythingDefault)
    let book = try await seeded.stores.main.read { transaction in try MoneyBook.load(from: transaction) }
    let settings = try #require(book.settings)
    let standings = try #require(try await MoneyReads.budgetStandings(in: seeded.stores, today: seeded.today))
    let kroner = try #require(standings.standing(of: MemoirUITestScenario.everythingDefault.recordID(.budget, "kroner")))

    #expect(settings.modules == Set(MemoirModule.allCases))
    #expect(settings.defaultCurrency == UITestContent.euro)
    #expect(settings.moneyScoredFrom == seeded.today)
    #expect(standings.homeBudget?.limitMinor == UITestContent.homeLimitMinor)
    #expect(kroner.budget.currency == UITestContent.kroner && kroner.budget.record.period == .monthly && kroner.limitMinor == 400_000)
    #expect(standings.consolidated.limitsPending == .none)
    let board = try await seeded.stores.main.load(TodayBoard.self, TodayBoardQuery(date: seeded.today))
    #expect(board.occurrences.map(\.quest.id) == [MemoirUITestScenario.everythingDefault.recordID(.quest, "walk")])
    #expect(try await seeded.closable(at: MemoirUITestScenario.everythingDefault.anchor).isEmpty)
  }

  @Test("should hold five closed months with their deposits, nothing left to close, a trip under way, a partial refund, two goals and two categories")
  func shouldHoldTheMoneyHistory() async throws {
    let scenario = MemoirUITestScenario.moneyHistory
    let seeded = try await SeededScenario.seed(scenario)
    try await seeded.expectClosesAgreeWithTheRules()
    let budgets = try await seeded.stores.main.read { transaction in try BudgetBook.load(from: transaction) }
    let deposits = budgets.deposits.sorted { $0.key.periodStart < $1.key.periodStart }

    #expect(deposits.map(\.key.budget) == Array(repeating: HomeBudget.id, count: 5))
    #expect(deposits.map { $0.value.amountMinor > 0 } == [false, false, true, true, true])
    #expect(try await seeded.closable(at: scenario.anchor).isEmpty)

    let standings = try #require(try await MoneyReads.budgetStandings(in: seeded.stores, today: seeded.today))
    let trip = try #require(standings.standing(of: scenario.recordID(.budget, "trip")))
    #expect(trip.budget.currency == UITestContent.kroner)
    #expect(trip.spend.spentMinor == 8_500 + 22_000 + 2_400 + 14_500 + 4_800)
    #expect(trip.spend.pending == .none)

    let refunded = scenario.recordID(.expense, "home-2026-06-02")
    let history = try await MoneyReads.history(of: refunded, in: seeded.stores)
    #expect(
      history.entries.contains { entry in
        guard case .refunded(let from, let to, _) = entry.action else { return false }
        return from - to == 1_250 && to > 0
      })

    let overview = try #require(try await SavingsReads.overview(in: seeded.stores, today: seeded.today))
    #expect(overview.forecasts.map(\.goal) == [scenario.recordID(.goal, "lisbon"), scenario.recordID(.goal, "headphones")])
    #expect(overview.balance.balanceMinor == deposits.reduce(0) { $0 + $1.value.amountMinor })

    let book = try await seeded.stores.main.read { transaction in try MoneyBook.load(from: transaction) }
    #expect(book.essentials.essential(UITestContent.category("pets")) == .byOwner(true))
    #expect(book.essentials.essential(UITestContent.category("hobbies")) == .byOwner(false))
  }

  @Test("should leave a goal that is reached, out of its cooling-off and named by an expense, ready to be marked bought with its rewards")
  func shouldHaveAGoalReadyToBuy() async throws {
    let scenario = MemoirUITestScenario.goalReady
    let seeded = try await SeededScenario.seed(scenario)
    try await seeded.expectClosesAgreeWithTheRules()
    let bike = scenario.recordID(.goal, "bike")
    let overview = try #require(try await SavingsReads.overview(in: seeded.stores, today: seeded.today))
    let home = try #require(try await MoneyReads.budgetStandings(in: seeded.stores, today: seeded.today)?.homeBudget?.limitMinor)
    let goal = try #require(try await seeded.stores.main.read { transaction in try SavingsBook.load(from: transaction) }.goals.first { $0.id == bike })

    guard case .reached(let buyFrom) = overview.forecast(of: bike)?.state else {
      Issue.record("the goal is reached, not \(String(describing: overview.forecast(of: bike)?.state))")
      return
    }
    #expect(buyFrom <= seeded.today)
    #expect(overview.isRewardEligible(bike))
    #expect(goal.targetMinor * 4 >= home)
    #expect(try await seeded.closable(at: scenario.anchor).isEmpty)
    let book = try await seeded.stores.main.read { transaction in try MoneyBook.load(from: transaction) }
    #expect(book.expenses.filter { $0.goal == bike }.map(\.fromSavingsMinor) == [48_000])

    let issuer = seeded.issuer
    let bought = try await seeded.stores.main.write { transaction in try GoalEdits.markBought(bike, issuer: issuer, in: &transaction) }
    #expect(bought != nil)
  }

  @Test("should leave Home's ended month closable from three days and an hour after it ended, and nothing an hour before the earliest close")
  func shouldLeaveAPeriodDue() async throws {
    let scenario = MemoirUITestScenario.periodDue
    let seeded = try await SeededScenario.seed(scenario)
    try await seeded.expectClosesAgreeWithTheRules()
    let closable = try await seeded.closable(at: scenario.anchor)
    let may = try UITestContent.date(2026, 5, 1)

    #expect(seeded.today == (try UITestContent.date(2026, 6, 4)))
    #expect(closable.map(\.key) == [MoneyCloseKey(budget: HomeBudget.id, periodStart: may)])
    let due = try #require(closable.first)
    #expect(due.outcome == .withinTypical)
    #expect(due.deposit.amountMinor > 0)
    #expect(try await seeded.closable(at: scenario.anchor.addingTimeInterval(-2 * 3_600)).isEmpty)
    #expect(try await seeded.stores.main.read { transaction in try BudgetBook.load(from: transaction) }.deposits.count == 3)

    let issuer = seeded.issuer
    let write = try await seeded.stores.main.write { transaction in try BudgetCloses.close(due, issuer: issuer, in: &transaction) }
    guard case .closed(_, let deposit) = write else {
      Issue.record("the period closes, not \(write)")
      return
    }
    #expect(deposit.amountMinor == due.deposit.amountMinor)
  }

  @Test("should start ten seconds before midnight on a day with quests, an expense, a meal and a journal entry logged")
  func shouldStartBeforeTheDayTurns() async throws {
    let scenario = MemoirUITestScenario.dayTurn
    let seeded = try await SeededScenario.seed(scenario)
    let clock = IssueClock(timeZone: scenario.timeZone)
    let anchorMillis = Int64(scenario.anchor.timeIntervalSince1970 * 1000)

    #expect(try clock.localDate(at: anchorMillis) == seeded.today)
    #expect(try clock.localDate(at: anchorMillis + 10_000) == seeded.today.adding(days: 1))
    #expect(try clock.localDate(at: anchorMillis + 9_999) == seeded.today)
    let board = try await seeded.stores.main.load(TodayBoard.self, TodayBoardQuery(date: seeded.today))
    #expect(board.openDay == seeded.today)
    #expect(Set(board.occurrences.filter { $0.log != nil }.map(\.quest.id)) == [scenario.recordID(.quest, "walk"), scenario.recordID(.quest, "lines")])
    #expect(try await LogReads.journal(in: seeded.stores, today: seeded.today).entries.count == 1)
    let book = try await seeded.stores.main.read { transaction in try MoneyBook.load(from: transaction) }
    #expect(book.expenses.contains { $0.occurredOn == seeded.today })
  }
}

extension MemoirUITestScenarioTests {
  @Test("should leave a quest at its reschedule cap today, so a move needs confirming and the budget says two of two are used")
  func shouldLeaveARescheduleCapReached() async throws {
    let scenario = MemoirUITestScenario.rescheduleCap
    let seeded = try await SeededScenario.seed(scenario)
    try await seeded.expectCleanReplay()
    let reading = scenario.recordID(.quest, "reading")
    let board = try await seeded.stores.main.load(TodayBoard.self, TodayBoardQuery(date: seeded.today))
    let today = try #require(board.occurrences.first { $0.quest.id == reading })

    #expect(board.occurrences.count == 1)
    #expect(today.status == .open)
    #expect(today.reschedule.used == RescheduleBudget.cap)
    #expect(today.reschedule.freesOn != nil)
    #expect(today.actions.reschedule == .needsConfirmation(.rescheduleBecomesPostpone(today.reschedule)))
    #expect(today.plannedMinute == 1140)
  }

  @Test("should leave the hero a returner after seven days away, its shield on the quest with the longer run")
  func shouldLeaveAReturner() async throws {
    let scenario = MemoirUITestScenario.returner
    let seeded = try await SeededScenario.seed(scenario)
    try await seeded.expectCleanReplay()
    let walk = scenario.recordID(.quest, "walk")
    let coming = try await seeded.stores.main.load(ComingBack.self, ComingBackQuery())

    #expect(coming.reason == .returner)
    #expect(coming.choices == [.keepOneQuestToday, .reviewWeek])
    #expect(coming.returner?.daysAbsent == 7)
    #expect(coming.returner?.shieldTarget == walk)
    #expect(coming.returner?.shieldTargetName == "Morning walk")
    #expect(coming.returner?.shieldPending == false)
    #expect(coming.recentlyMissed.count == 2)
  }
}

extension MemoirUITestScenarioTests {
  @Test("should leave the veteran hero coins for the sunrise theme and a fresh day of two open quests")
  func shouldLeaveCoinsForACosmetic() async throws {
    let scenario = MemoirUITestScenario.veteran
    let seeded = try await SeededScenario.seed(scenario)
    try await seeded.expectCleanReplay()
    let deck = try await seeded.stores.main.load(HeroDeck.self, HeroDeckQuery())
    let board = try await seeded.stores.main.load(TodayBoard.self, TodayBoardQuery(date: seeded.today))

    #expect(deck.coins >= CosmeticID.themeSunrise.priceCoins ?? 0, "coins=\(deck.coins)")
    #expect(board.occurrences.count == 2)
    #expect(board.occurrences.allSatisfy { $0.status == .open })
  }
}
