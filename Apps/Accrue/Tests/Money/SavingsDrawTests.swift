import AccrueCore
import Foundation
import ShadowAppShell
import ShadowCore
import ShadowStore
import Testing

@testable import Accrue

@MainActor
@Suite("Expense form savings", TestTimeLimit.standard)
struct SavingsDrawTests {
  private typealias W = SavingsWorld
  private let current = Locale.autoupdatingCurrent

  private func saved(_ world: W, _ id: UUID) async throws -> ExpenseRecord {
    try #require(try await MoneyFixture.expenseEntries(world.context).first { $0.record.id == id }?.record)
  }

  @Test("should offer no part from savings on an everyday expense, new or saved")
  func leavesEverydayExpensesAlone() async throws {
    let world = try await W()
    #expect(try await !world.form().offersSavings)
    let expense = try await world.expense(30_000, note: "Shoes")
    #expect(try await !world.form(.edit(expense)).offersSavings)
  }

  @Test("should open a goal's purchase with its cost and what savings hold for it, and save both with the goal")
  func buysAGoal() async throws {
    let world = try await W()
    let form = try await world.form(.buying(try await world.goal(W.bike)))
    #expect(form.offersSavings && form.goalName == "New bike" && form.note == "New bike")
    #expect(form.amountText == "1000.00" && form.fromSavingsText == "400.00")
    #expect(!form.hasChanges && !form.canChangeCurrency && !form.isEditing)
    #expect(form.savingsNotes(locale: W.english).map(\.text) == ["A goal can be bought from 3 days after it was made.", "Available to draw: €1,400.00"])
    form.amountText = "150"
    form.fromSavingsText = "120"
    #expect(form.hasChanges)
    let id = try #require(await form.save())
    let expense = try await saved(world, id)
    #expect(expense.fromSavingsMinor == 12_000 && expense.goal == W.bike)
  }

  @Test("should open a second purchase of a goal with what its target still costs")
  func buysTheRestOfAGoal() async throws {
    let world = try await W()
    try await world.expense(30_000, fromSavings: 30_000, goal: W.bike)
    let form = try await world.form(.buying(try await world.goal(W.bike)))
    #expect(form.amountText == "700.00" && form.fromSavingsText == "100.00")
  }

  @Test("should refuse to raise a small draw that buys no goal, naming the budget's one-off threshold")
  func refusesASmallDraw() async throws {
    let world = try await W()
    let expense = try await world.expense(5_000, fromSavings: 1_000)
    let form = try await world.form(.edit(expense))
    #expect(form.offersSavings && form.goalName == nil)
    form.fromSavingsText = "50"
    #expect(await form.save() == nil)
    let threshold = MoneyText.formatted(W.oneOff, MoneyFixture.euro, locale: current)
    #expect(form.failure?.headline == String(localized: "Savings are for one-off purchases: in this budget, \(threshold) or more.", table: "Writing"))
    #expect(form.failure?.detail == "accrue_finance.not_one_off")
    #expect(try await saved(world, expense.id).fromSavingsMinor == 1_000)
  }

  @Test("should name what savings can cover when a draw is larger")
  func refusesTooLargeADraw() async throws {
    let world = try await W()
    let form = try await world.form(.buying(try await world.goal(W.bike)))
    form.amountText = "3000"
    form.fromSavingsText = "2000"
    let available = MoneyText.formatted(140_000, MoneyFixture.euro, locale: current)
    #expect(form.fromSavingsIssue == String(localized: "Your savings can cover up to \(available) right now.", table: "Money"))
    #expect(!form.canSave)
    form.fromSavingsText = "0"
    #expect(form.fromSavingsIssue == String(localized: "Enter an amount above zero, or leave it empty.", table: "Money"))
    form.amountText = "100"
    form.fromSavingsText = "200"
    #expect(form.fromSavingsIssue == String(localized: "The part from savings can’t be more than the expense.", table: "Money"))
  }

  @Test("should give the day a goal can be bought from while it cools off")
  func waitsForTheCoolingOff() async throws {
    let world = try await W(goals: [W.goal(W.bike, createdOn: "2026-03-02")])
    let form = try await world.form(.buying(try await world.goal(W.bike)))
    let day = MoneyDates.text(W.date("2026-03-05"), locale: W.english)
    #expect(form.goalIssue == String(localized: "This goal can be bought from \(day), a few days after it was made.", table: "Money"))
    #expect(!form.canSave)
  }

  @Test("should keep a goal's purchase in the goal's currency")
  func keepsTheGoalsCurrency() async throws {
    let world = try await W()
    try await BudgetFixture.create(world.context, BudgetDraft(currency: MoneyFixture.krone, period: .monthly))
    let form = try await world.form(.buying(try await world.goal(W.bike)))
    form.select(MoneyFixture.krone)
    #expect(form.currency == MoneyFixture.euro && form.savingsPot?.balance.balanceMinor == 40_000)
  }

  @Test("should read the part from savings in the owner's locale, and mark one that does not read")
  func readsThePart() async throws {
    let world = try await W()
    let form = try await world.form(.buying(try await world.goal(W.bike)), locale: MoneyFixture.german)
    #expect(form.fromSavingsText == "400,00")
    form.fromSavingsText = "12,345"
    #expect(form.fromSavingsIssue != nil)
    #expect(!form.canSave)
    form.fromSavingsText = "250,50"
    #expect(form.fromSavings == .success(25_050))
    form.fromSavingsText = ""
    #expect(form.fromSavings == .success(nil))
    #expect(form.canSave)
  }

  @Test("should keep a deleted goal an expense names, and save other changes without checking it again")
  func keepsADeletedGoal() async throws {
    let world = try await W()
    let expense = try await world.expense(30_000, fromSavings: 10_000, goal: W.bike, note: "Bike")
    try await world.context.writer.write { _, transaction in try GoalEdits.delete(W.bike, in: &transaction) }
    let form = try await world.form(.edit(expense))
    #expect(form.goal == W.bike)
    #expect(form.goalName == String(localized: "A deleted goal", table: "Money"))
    #expect(form.fromSavingsText == "100.00")
    #expect(form.savingsNotes(locale: W.english).last?.text == "Available to draw: €1,300.00, besides what this expense already draws.")
    form.note = "Bike, second hand"
    #expect(await form.save() == expense.id)
    let saved = try await saved(world, expense.id)
    #expect(saved.goal == W.bike && saved.fromSavingsMinor == 10_000 && saved.note == "Bike, second hand")
  }

  @Test("should name the savings refusals with the expense's currency, and fall back without it")
  func presentsSavingsRefusals() {
    let notOneOff = AccrueWriteError.finance(.notOneOff(thresholdMinor: 50_000))
    let named = WritingErrors.presented(notOneOff, savingsIn: MoneyFixture.krone)
    #expect(named?.headline.contains(MoneyText.formatted(50_000, MoneyFixture.krone, locale: current)) == true)
    #expect(named?.detail == "accrue_finance.not_one_off")
    let plain = String(localized: "Savings are for one-off purchases, and this expense is below this budget’s one-off amount.", table: "Writing")
    #expect(WritingErrors.presented(notOneOff)?.headline == plain)
    #expect(WritingErrors.presented(AccrueWriteError.finance(.notOneOff(thresholdMinor: nil)), savingsIn: MoneyFixture.krone)?.headline == plain)
    #expect(WritingErrors.presented(AccrueWriteError.cancelled, savingsIn: MoneyFixture.krone) == nil)
  }
}

@MainActor
@Suite("Category essentials", TestTimeLimit.standard)
struct CategoryEssentialTests {
  @Test("should mark a category essential, then go back to its default")
  func togglesEssential() async throws {
    let context = try await MoneyFixture.context()
    let model = CategoriesModel(context: context)
    let task = Task { await model.run() }
    defer { task.cancel() }
    func entry() -> CategoryEntry? { model.overview.state.value?.overview.categories.first { $0.key == MoneyFixture.food } }
    try await TestClock.until("the categories are read") { entry() != nil }
    #expect(entry()?.essential == .byDefault(false))
    #expect(CategoryCopy.essential(try #require(entry())) == nil)

    await model.setEssential(MoneyFixture.food, true)
    #expect(model.failure == nil)
    #expect(model.notice == String(localized: "Marked essential. Goal tips won’t suggest spending less on it.", table: "Money"))
    try await TestClock.until("the choice is read") { entry()?.essential == .byOwner(true) }
    #expect(CategoryCopy.essential(try #require(entry())) == String(localized: "Essential", table: "Money"))
    #expect(entry()?.label == "Food", "the record is created with the built-in's stored label")

    await model.setEssential(MoneyFixture.food, nil)
    try await TestClock.until("the default is read") { entry()?.essential == .byDefault(false) }
    #expect(!CategoryCopy.offersEssential(try #require(model.overview.state.value?.overview.categories.first { $0.key == MoneyFixture.uncategorised })))
  }
}
