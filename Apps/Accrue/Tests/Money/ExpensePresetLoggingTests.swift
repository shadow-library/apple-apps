import AccrueCore
import Foundation
import ShadowAppShell
import ShadowCore
import ShadowDesignSystem
import ShadowStore
import Testing

@testable import Accrue

@Suite("Expense preset logging", TestTimeLimit.standard)
@MainActor
struct ExpensePresetLoggingTests {
  nonisolated private static let coffee = UUID(uuidString: "00000000-0000-7000-8000-0000000000b1")!
  nonisolated private static let shawarma = UUID(uuidString: "00000000-0000-7000-8000-0000000000b2")!

  private static func seed(_ context: AccrueScreenContext, _ id: UUID, _ draft: ExpensePresetDraft) async throws -> ExpensePresetEntry {
    try await context.writer.write { _, transaction in _ = try ExpensePresetEdits.create(draft, id: id, in: &transaction) }
    return try #require(try await ExpensePresetReads.load(in: context.store).first { $0.id == id })
  }

  private static func coffee(
    _ context: AccrueScreenContext, currency: CurrencyCode = MoneyFixture.euro, category: CategoryKey = MoneyFixture.food,
    tap: StoredChoice<ExpensePresetTap> = .known(.logNow)
  ) async throws -> ExpensePresetEntry {
    try await seed(context, Self.coffee, ExpensePresetDraft(name: "Coffee", unitMinor: 450, currency: currency, category: category, merchant: "Kiosk", tap: tap))
  }

  @Test("should log one from a tap with the preset's terms, dated by the day where the device is, with no budget override")
  func logsOne() async throws {
    let samoa = try #require(TimeZone(identifier: "Pacific/Pago_Pago"))
    let context = try await MoneyFixture.context(deviceZone: samoa, minute: 60)
    let entry = try await Self.coffee(context)
    let logger = ExpensePresetLogger(context: context)

    guard case .logged(let id) = await logger.tap(entry) else { throw TestFailure("expected the tap to log") }

    let expense = try #require(try await MoneyFixture.liveExpenses(context).first { $0.id == id })
    #expect(expense.amountMinor == 450 && expense.currency == MoneyFixture.euro && expense.category == MoneyFixture.food)
    #expect(expense.merchant == "Kiosk" && expense.note == "Coffee")
    #expect(expense.occurredOn == TestClock.day(-1), "one in the morning in UTC is the afternoon before at UTC−11")
    #expect(expense.loggedZone == samoa.identifier)
    #expect(expense.budget == nil && expense.goal == nil && expense.fromSavingsMinor == nil)
    #expect(logger.failure == nil && !logger.isLogging)
  }

  @Test("should ask for a second tap before logging the same preset again within moments")
  func guardsARepeat() async throws {
    let context = try await MoneyFixture.context()
    let entry = try await Self.coffee(context)
    let start = ContinuousClock.now
    let offset = Recorded<Duration>()
    offset.append(.zero)
    let logger = ExpensePresetLogger(context: context) { start + (offset.values.last ?? .zero) }

    guard case .logged = await logger.tap(entry) else { throw TestFailure("expected the first tap to log") }
    offset.append(.milliseconds(500))
    #expect(await logger.tap(entry) == .confirmRelog)
    #expect(logger.confirming == Self.coffee)
    offset.append(.milliseconds(700))
    #expect(await logger.tap(entry) == .ignored, "a second tap that lands at once is a bounce")
    offset.append(.milliseconds(1_000))
    guard case .logged = await logger.tap(entry) else { throw TestFailure("expected the confirming tap to log") }
    #expect(logger.confirming == nil)

    #expect(try await MoneyFixture.liveExpenses(context).count == 2)
  }

  @Test("should ask how many, then log that many times the unit price with the quantity in the note")
  func logsAQuantity() async throws {
    let context = try await MoneyFixture.context()
    let entry = try await Self.seed(
      context, Self.shawarma,
      ExpensePresetDraft(name: "Shawarma", unitMinor: 1_200, currency: MoneyFixture.euro, category: MoneyFixture.food, tap: .known(.asksQuantity)))
    let logger = ExpensePresetLogger(context: context)

    #expect(await logger.tap(entry) == .asksQuantity(entry))
    #expect(try await MoneyFixture.liveExpenses(context).isEmpty, "asking writes nothing")

    #expect(await logger.log(entry, quantity: 100) == nil)
    #expect(logger.failure?.headline == String(localized: "Choose how many, from 1 to 99.", table: "Writing"))
    let id = try #require(await logger.log(entry, quantity: 3))
    let expense = try #require(try await MoneyFixture.liveExpenses(context).first { $0.id == id })
    #expect(expense.amountMinor == 3_600 && expense.note == "3 × Shawarma" && logger.failure == nil)
    #expect(
      ExpensePresetCopy.total(entry.preset, quantity: 3, totalMinor: 3_600, locale: MoneyFixture.english) == "3 × €12.00 = €36.00")
  }

  @Test("should open the filled-in form for a preset whose currency is no longer offered, whose category is archived, or whose tap is unknown")
  func opensTheForm() async throws {
    let context = try await MoneyFixture.context(budgets: [MoneyFixture.euro])
    let logger = ExpensePresetLogger(context: context)

    let krone = try await Self.coffee(context, currency: MoneyFixture.krone)
    #expect(krone.readiness == .needsForm(.currencyNotOffered))
    let prefill = ExpensePrefill(amountMinor: 450, currency: MoneyFixture.krone, category: MoneyFixture.food, merchant: "Kiosk", note: "Coffee")
    #expect(await logger.tap(krone) == .opensForm(prefill))

    let gone = CategoryKey("vanished")!
    let archived = try await Self.seed(
      context, Self.shawarma, ExpensePresetDraft(name: "Shawarma", unitMinor: 1_200, currency: MoneyFixture.euro, category: gone, tap: .known(.asksQuantity)))
    #expect(archived.readiness == .needsForm(.categoryUnavailable))
    #expect(
      await logger.tap(archived) == .opensForm(ExpensePrefill(amountMinor: 1_200, currency: MoneyFixture.euro, category: gone, merchant: nil, note: "Shawarma")))

    let later = UUID(uuidString: "00000000-0000-7000-8000-0000000000b3")!
    let unknown = try await Self.seed(
      context, later, ExpensePresetDraft(name: "Tea", unitMinor: 300, currency: MoneyFixture.euro, category: MoneyFixture.food, tap: .unknown("asks_twice")))
    #expect(unknown.readiness == .ready)
    #expect(await logger.tap(unknown) == .opensForm(ExpensePrefill(amountMinor: 300, currency: MoneyFixture.euro, category: MoneyFixture.food, merchant: nil, note: "Tea")))
    #expect(try await MoneyFixture.liveExpenses(context).isEmpty)
  }

  @Test("should delete the logged expense from the toast's Undo, and leave one already deleted as it is")
  func undoes() async throws {
    let context = try await MoneyFixture.context()
    let entry = try await Self.coffee(context)
    let logger = ExpensePresetLogger(context: context)
    guard case .logged(let id) = await logger.tap(entry) else { throw TestFailure("expected the tap to log") }

    let toast = logger.loggedToast(name: entry.preset.name, expense: id)
    #expect(String(localized: toast.message) == "Coffee logged.")
    let undo = try #require(toast.action)
    #expect(undo.identifier == MoneyAccessibilityID.presetToastUndo)
    undo.perform()
    try await TestClock.until("the Undo deletes the expense") { try await MoneyFixture.liveExpenses(context).isEmpty }
    let deleted = try await MoneyFixture.expenseEntries(context)
    #expect(deleted.count == 1 && deleted.first?.isRemoved == true)

    #expect(await logger.undo(id))
    #expect(try await MoneyFixture.expenseEntries(context) == deleted, "nothing left to undo")
  }

  @Test("should show the refusal and write nothing when the preset was deleted on another device before the tap")
  func refusesAGonePreset() async throws {
    let context = try await MoneyFixture.context()
    let entry = try await Self.coffee(context)
    try await context.writer.write { _, transaction in try ExpensePresetEdits.delete(Self.coffee, in: &transaction) }
    let logger = ExpensePresetLogger(context: context)

    #expect(await logger.tap(entry) == .failed)
    #expect(logger.failure?.headline == String(localized: "That’s no longer available.", table: "Writing"))
    #expect(try await MoneyFixture.liveExpenses(context).isEmpty)
    #expect(!logger.isLogging)
  }

  @Test("should open a prefilled form unchanged and save it as a new expense, keeping a category no longer offered")
  func savesAPrefilledForm() async throws {
    let context = try await MoneyFixture.context()
    let gone = CategoryKey("vanished")!
    let prefill = ExpensePrefill(amountMinor: 3_600, currency: MoneyFixture.krone, category: gone, merchant: "Grill", note: "3 × Shawarma")
    let form = ExpenseForm(mode: .prefilled(prefill), options: try await MoneyFixture.options(context), context: context, locale: MoneyFixture.english)
    #expect(form.amountText == "36.00" && form.currency == MoneyFixture.krone && form.category == gone)
    #expect(form.note == "3 × Shawarma" && form.merchant == "Grill" && form.occurredOn == TestClock.day0)
    #expect(form.canChangeCurrency && form.categories.first == gone)
    #expect(!form.hasChanges && form.canSave)

    form.occurredOn = TestClock.day(-1)
    #expect(form.currency == MoneyFixture.krone, "the preset's currency stays when the date moves")
    let id = try #require(await form.save())
    let expense = try #require(try await MoneyFixture.liveExpenses(context).first { $0.id == id })
    #expect(expense.amountMinor == 3_600 && expense.currency == MoneyFixture.krone && expense.category == gone)
    #expect(expense.note == "3 × Shawarma" && expense.merchant == "Grill" && expense.occurredOn == TestClock.day(-1))
    #expect(expense.budget == nil && expense.loggedZone == TestClock.utc.identifier)
  }

  @Test("should show a prefilled currency that lost its budget, and save only once one with a budget is picked")
  func holdsAPrefillWithoutABudget() async throws {
    let context = try await MoneyFixture.context(budgets: [MoneyFixture.euro])
    let prefill = ExpensePrefill(amountMinor: 3_600, currency: MoneyFixture.krone, category: MoneyFixture.food, merchant: nil, note: "Shawarma")
    let form = ExpenseForm(mode: .prefilled(prefill), options: try await MoneyFixture.options(context), context: context, locale: MoneyFixture.english)
    #expect(form.currencies == [MoneyFixture.krone, MoneyFixture.euro] && form.assignedBudget == nil && !form.canSave)

    form.select(MoneyFixture.euro)

    #expect(form.currencies == [MoneyFixture.euro] && form.canSave)
    #expect(await form.save() != nil)
  }

  @Test("should fill a new expense from a preset over what was typed")
  func fillsANewExpense() async throws {
    let context = try await MoneyFixture.context()
    let entry = try await Self.coffee(context, currency: MoneyFixture.krone)
    let form = ExpenseForm(mode: .create, options: try await MoneyFixture.options(context), context: context, locale: MoneyFixture.english)
    form.amountText = "9"
    form.note = "Lunch"

    form.fill(ExpensePrefill(entry.preset))
    #expect(form.amountText == "4.50" && form.currency == MoneyFixture.krone && form.category == MoneyFixture.food)
    #expect(form.note == "Coffee" && form.merchant == "Kiosk" && form.hasChanges)
    form.occurredOn = TestClock.day(-40)
    #expect(form.currency == MoneyFixture.krone, "a filled currency stays as a picked one would")
  }

  @Test(
    "should read only whole numbers as a quantity, in any script", arguments: [("3", 3), (" 12 ", 12), ("٣", 3), ("1.5", nil), ("1,5", nil), ("-2", nil), ("", nil), ("2x", nil)])
  func readsWholeQuantities(text: String, quantity: Int?) {
    #expect(ExpensePresetQuantitySheet.wholeNumber(text) == quantity)
  }
}

private struct TestFailure: Error, CustomStringConvertible {
  let description: String

  init(_ description: String) {
    self.description = description
  }
}
