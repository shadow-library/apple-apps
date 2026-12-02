import Foundation
import MemoirCore
import ShadowAppShell
import ShadowCore
import ShadowStore
import Testing

@testable import Memoir

@Suite("Spoken money", TestTimeLimit.quick)
struct SpokenMoneyTests {
  @Test("should speak an amount with the currency's own places and name, whatever its exponent")
  func speaksExponents() {
    let english = MoneyFixture.english
    #expect(MoneyText.spoken(1944, MoneyFixture.euro, locale: english) == "19.44 euros")
    #expect(MoneyText.spoken(500, MoneyFixture.yen, locale: english) == "500 Japanese yen")
    #expect(MoneyText.spoken(1500, MoneyFixture.dinar, locale: english) == "1.500 Kuwaiti dinars")
    #expect(MoneyText.spoken(-250, MoneyFixture.euro, locale: english).contains("2.50"))
  }

  @Test("should never read a currency code letter by letter")
  func avoidsCodes() {
    #expect(!MoneyText.spoken(14_500, MoneyFixture.krone, locale: MoneyFixture.english).contains("NOK"))
  }
}

@Suite("Expense row speech", TestTimeLimit.standard)
@MainActor
struct ExpenseRowSpeechTests {
  private func contents(_ context: MemoirScreenContext, rows: Int) async throws -> [ExpenseRowContent] {
    let model = MoneyModel(context: context)
    let running = Task { await model.run() }
    defer { running.cancel() }
    let listing = try await MoneyFixture.loaded(model.list.listing, "the rows") { $0.rows.total == rows }
    return listing.rows.items.map { ExpenseRowContent($0, home: listing.home, categoryName: { MoneyLabels.categoryName($0) }, locale: MoneyFixture.english) }
  }

  @Test("should speak a foreign expense with its name, category, date, spoken amount and that its rate is pending")
  func speaksAForeignRow() async throws {
    let context = try await MoneyFixture.context(enabled: [MoneyFixture.euro, MoneyFixture.krone, MoneyFixture.yen, MoneyFixture.dinar])
    let long = "Smørrebrød og kaffe på den lille bager på hjørnet af Vesterbrogade"
    try await MoneyFixture.expense(context, 29_900, MoneyFixture.krone, merchant: long)
    let content = try #require(try await contents(context, rows: 1).first)

    #expect(content.title == long)
    #expect(content.spoken.hasPrefix("\(long), Food, Mar 2, 2026, 299.00 Norwegian kroner"))
    #expect(content.spoken.hasSuffix(String(localized: "Rate pending", table: "Money")))
    #expect(!content.spoken.contains("NOK"))
  }

  @Test("should speak whole-unit and three-decimal expenses without inventing decimals")
  func speaksOtherExponents() async throws {
    let context = try await MoneyFixture.context(enabled: [MoneyFixture.euro, MoneyFixture.krone, MoneyFixture.yen, MoneyFixture.dinar])
    try await MoneyFixture.expense(context, 500, MoneyFixture.yen, note: "Ramen")
    try await MoneyFixture.expense(context, 1500, MoneyFixture.dinar, note: "Dates")
    let spoken = try await contents(context, rows: 2).map(\.spoken)

    #expect(spoken.contains { $0.contains("Ramen") && $0.contains("500 Japanese yen") })
    #expect(spoken.contains { $0.contains("Dates") && $0.contains("1.500 Kuwaiti dinars") })
  }

  @Test("should not repeat the category when it is the title, and leave out a pending note for a home expense")
  func skipsRepeats() async throws {
    let context = try await MoneyFixture.context()
    try await MoneyFixture.expense(context, 1944)
    let content = try #require(try await contents(context, rows: 1).first)

    #expect(content.title == "Food")
    #expect(content.spoken == "Food, Mar 2, 2026, 19.44 euros")
  }

  @Test("should give an owner-made category a neutral glyph rather than a question mark")
  func ownerCategoryGlyph() {
    let pets = CategoryKey("pets")!
    #expect(MoneyLabels.categorySymbol(pets) == "tag")
    #expect(MoneyLabels.categorySymbol(MoneyFixture.food) == "cup.and.saucer")
    #expect(MoneyLabels.categoryName(pets, label: "Pets") == "Pets")
  }
}

@Suite("Ended trips", TestTimeLimit.standard)
@MainActor
struct EndedTripTests {
  @Test("should say how an ended trip finished instead of a live pace")
  func readsOutcome() async throws {
    let context = try await MoneyFixture.context()
    let within = try await BudgetFixture.create(context, BudgetFixture.trip("Within", from: -3, through: -3))
    let over = try await BudgetFixture.create(context, BudgetFixture.trip("Over", from: -2, through: -1, limit: 1_000))
    try await MoneyFixture.expense(context, 1_500, on: TestClock.day(-1))
    try await MoneyFixture.expense(context, 100, on: TestClock.day(-3))

    let standings = try await BudgetFixture.standings(context)
    let withinRow = BudgetRowContent(try #require(standings.standing(of: within)), locale: BudgetFixture.english)
    let overRow = BudgetRowContent(try #require(standings.standing(of: over)), locale: BudgetFixture.english)

    #expect(withinRow.status == "Finished within budget" && withinRow.tone == .neutral)
    #expect(overRow.status == "Finished over by €5.00" && overRow.tone == .warning)
    for row in [withinRow, overRow] {
      #expect(!row.status.contains("On track") && !row.accessibilityLabel.contains("On track"))
      #expect(!row.details.contains { $0.hasSuffix("a day to stay within") })
    }
  }

  @Test("should list the running budgets apart from the ended trips, newest ended first")
  func groupsEnded() async throws {
    let context = try await MoneyFixture.context()
    let older = try await BudgetFixture.create(context, BudgetFixture.trip("Older", from: -3, through: -3))
    let newer = try await BudgetFixture.create(context, BudgetFixture.trip("Newer", from: -2, through: -1))
    let current = try await BudgetFixture.create(context, BudgetFixture.trip("Now", from: 0, through: 2))
    let upcoming = try await BudgetFixture.create(context, BudgetFixture.trip("Soon", from: 4, through: 6))
    let standings = try await BudgetFixture.standings(context)

    #expect(standings.ended.map(\.id) == [newer, older])
    #expect(Set(standings.running.map(\.id)) == [HomeBudget.id, current, upcoming])
    #expect(standings.running.count + standings.ended.count == standings.budgets.count)
  }
}

@Suite("Ended trips list", TestTimeLimit.quick)
struct EndedTripsPagingTests {
  @Test("should show the newest three and offer the rest behind one button")
  func showsThree() {
    let ended = [1, 2, 3, 4, 5]

    #expect(EndedBudgets.shown(ended, showsAll: false) == [1, 2, 3])
    #expect(EndedBudgets.offersMore(ended, showsAll: false))
    #expect(EndedBudgets.shown(ended, showsAll: true) == ended)
    #expect(!EndedBudgets.offersMore(ended, showsAll: true))
  }

  @Test("should offer no button for three trips or fewer")
  func noButton() {
    #expect(EndedBudgets.shown([1, 2, 3], showsAll: false) == [1, 2, 3])
    #expect(!EndedBudgets.offersMore([1, 2, 3], showsAll: false))
    #expect(EndedBudgets.shown([Int](), showsAll: false).isEmpty)
  }
}

@Suite("Money game card copy", TestTimeLimit.quick)
struct MoneyGameCardCopyTests {
  @Test("should not repeat the card's title in the streak line")
  func streakDoesNotRepeatTheTitle() {
    #expect(MoneyGameCopy.streak(22) == "22 weeks in a row")
    #expect(MoneyGameCopy.streak(1) == "1 week in a row")
    #expect(!MoneyGameCopy.streak(22).contains("Money streak"))
  }

  @Test("should read logged days against the goal only while it is short of it")
  func weekCounts() {
    #expect(MoneyGameCopy.week(covered: 3, required: 5) == "This week: 3 of 5 days logged")
    #expect(MoneyGameCopy.week(covered: 5, required: 5) == "This week: 5 days logged, goal met")
    #expect(MoneyGameCopy.week(covered: 7, required: 5) == "This week: 7 days logged, goal met")
    #expect(MoneyGameCopy.week(covered: 1, required: 1) == "This week: 1 day logged, goal met")
  }

  @Test("should say last week counts once its goal is met, and still open while it is short")
  func settlingCounts() {
    #expect(MoneyGameCopy.settling(covered: 7, required: 5) == "Last week counts: 7 days logged, goal met")
    #expect(MoneyGameCopy.settling(covered: 4, required: 5) == "Last week: 4 of 5 days logged, still open")
    #expect(!MoneyGameCopy.settling(covered: 7, required: 5).contains("of 5"))
  }
}

@Suite("Goal copy and notices", TestTimeLimit.standard)
@MainActor
struct GoalListCopyTests {
  @Test("should start a new goal on a neutral symbol, not the bicycle")
  func defaultGoalSymbol() async throws {
    let world = try await SavingsWorld(goals: [])
    let form = GoalForm(editing: nil, home: MoneyFixture.euro, today: TestClock.day0, context: world.context, locale: MoneyFixture.english)

    #expect(form.symbol == GoalCopy.defaultSymbol && form.symbol != "bicycle")
    #expect(GoalCopy.symbols.first == GoalCopy.defaultSymbol)
    #expect(GoalCopy.symbolName(GoalCopy.defaultSymbol) == "Target" && GoalCopy.symbolName("unknown.symbol") == "Goal")
  }

  @Test("should warn that buying is final, and mention rewards only for a goal that earns them")
  func boughtWarning() {
    let plain = GoalCopy.boughtWarning(rewarded: false)
    let rewarded = GoalCopy.boughtWarning(rewarded: true)

    #expect(plain.contains("can’t undo") && rewarded.contains("can’t undo"))
    #expect(!plain.contains("rewards") && rewarded.contains("rewards"))
  }

  @Test("should keep the deleted notice on the model of the screen that deleted the goal, so the detail can show it")
  func deletedNotice() async throws {
    let world = try await SavingsWorld()
    let model = GoalsModel(context: world.context)

    #expect(await model.delete(SavingsWorld.bike))
    #expect(model.notice == .deleted)
    #expect(GoalCopy.notice(.deleted) == "Deleted.")
    #expect(GoalCopy.identifier(of: .deleted) == MoneyAccessibilityID.goalNoticeDeleted)
  }

  @Test("should not mark a goal bought by itself: only the model's markBought writes it, and a refusal keeps the goal active")
  func refusedPurchaseKeepsTheGoal() async throws {
    let world = try await SavingsWorld()
    let model = GoalsModel(context: world.context)

    #expect(await model.markBought(SavingsWorld.bike) == false)
    #expect(model.notice == nil)
    #expect(model.failure?.detail == FinanceError.goalNotPurchased(SavingsWorld.bike).code)
    #expect(try await world.goal(SavingsWorld.bike).state == .known(.active))
  }
}

@Suite("Failure speech", TestTimeLimit.quick)
struct FailureSpeechTests {
  @Test("should keep the sentence and the code of a refusal apart")
  func separatesSentenceAndCode() {
    let failure = WritingErrors.presented(FinanceError.goalNotPurchased(UUID()))
    #expect(failure?.headline == "Pick this goal on the expense that bought it first.")
    #expect(failure?.detail == "memoir_finance.goal_not_purchased")
  }
}
