import AccrueCore
import Foundation
import ShadowAppShell
import ShadowCore
import ShadowStore
import Testing

@testable import Accrue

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
  private func contents(_ context: AccrueScreenContext, rows: Int) async throws -> [ExpenseRowContent] {
    let model = OverviewModel(context: context)
    let running = Task { await model.run() }
    defer { running.cancel() }
    let listing = try await MoneyFixture.loaded(model.list.listing, "the rows") { $0.rows.total == rows }
    return listing.rows.items.map { ExpenseRowContent($0, categoryName: { MoneyLabels.categoryName($0) }, locale: MoneyFixture.english) }
  }

  @Test("should speak an expense with its name, category, date and spoken amount in its own currency")
  func speaksARow() async throws {
    let context = try await MoneyFixture.context()
    let long = "Smørrebrød og kaffe på den lille bager på hjørnet af Vesterbrogade"
    try await MoneyFixture.expense(context, 29_900, MoneyFixture.krone, merchant: long)
    let content = try #require(try await contents(context, rows: 1).first)

    #expect(content.title == long && content.category == "Food" && content.warning == nil)
    #expect(content.spoken == "\(long), Food, Mar 2, 2026, 299.00 Norwegian kroner")
  }

  @Test("should say on the row and aloud that an expense whose budget was deleted counts in none")
  func warnsWithoutABudget() async throws {
    let context = try await MoneyFixture.context()
    try await MoneyFixture.expense(context, 29_900, MoneyFixture.krone)
    try await context.writer.write { moment, transaction in try BudgetEdits.delete(MoneyFixture.kroner, today: moment.today, in: &transaction) }
    let content = try #require(try await contents(context, rows: 1).first)

    #expect(content.warning == String(localized: "In no budget", table: "Money"))
    #expect(content.spoken.hasSuffix(String(localized: "In no budget", table: "Money")))
  }

  @Test("should speak whole-unit and three-decimal expenses without inventing decimals")
  func speaksOtherExponents() async throws {
    let context = try await MoneyFixture.context(budgets: [MoneyFixture.euro, MoneyFixture.krone, MoneyFixture.yen, MoneyFixture.dinar])
    try await MoneyFixture.expense(context, 500, MoneyFixture.yen, note: "Ramen")
    try await MoneyFixture.expense(context, 1500, MoneyFixture.dinar, note: "Dates")
    let spoken = try await contents(context, rows: 2).map(\.spoken)

    #expect(spoken.contains { $0.contains("Ramen") && $0.contains("500 Japanese yen") })
    #expect(spoken.contains { $0.contains("Dates") && $0.contains("1.500 Kuwaiti dinars") })
  }

  @Test("should not repeat the category when it is the title")
  func skipsRepeats() async throws {
    let context = try await MoneyFixture.context()
    try await MoneyFixture.expense(context, 1944)
    let content = try #require(try await contents(context, rows: 1).first)

    #expect(content.title == "Food" && content.category == nil)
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
    #expect(Set(standings.running.map(\.id)) == [MoneyFixture.main, MoneyFixture.kroner, current, upcoming])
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

@Suite("Goal copy and notices", TestTimeLimit.standard)
@MainActor
struct GoalListCopyTests {
  @Test("should start a new goal on a neutral symbol, not the bicycle")
  func defaultGoalSymbol() async throws {
    let world = try await SavingsWorld(goals: [])
    let form = GoalForm(currency: MoneyFixture.euro, from: [MoneyFixture.euro], today: TestClock.day0, context: world.context, locale: MoneyFixture.english)

    #expect(form.symbol == GoalCopy.defaultSymbol && form.symbol != "bicycle")
    #expect(GoalCopy.symbols.first == GoalCopy.defaultSymbol)
    #expect(GoalCopy.symbolName(GoalCopy.defaultSymbol) == "Target" && GoalCopy.symbolName("unknown.symbol") == "Goal")
  }

  @Test("should warn that buying is final")
  func boughtWarning() {
    #expect(GoalCopy.boughtWarning.contains("can’t undo"))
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
    #expect(failure?.detail == "accrue_finance.goal_not_purchased")
  }
}
