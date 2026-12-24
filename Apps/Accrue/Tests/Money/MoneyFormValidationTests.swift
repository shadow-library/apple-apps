import AccrueCore
import Foundation
import ShadowAppShell
import ShadowCore
import ShadowStore
import Testing

@testable import Accrue

@MainActor
@Suite("MoneyFormValidation", TestTimeLimit.standard)
struct MoneyFormValidationTests {
  private func expenseForm(_ context: AccrueScreenContext, locale: Locale = MoneyFixture.english) async throws -> ExpenseForm {
    ExpenseForm(mode: .create, options: try await MoneyFixture.options(context), context: context, locale: locale)
  }

  @Test("should refuse a zero expense in every currency and accept the smallest unit")
  func refusesZeroExpenses() async throws {
    let context = try await MoneyFixture.context(budgets: [MoneyFixture.euro, MoneyFixture.yen, MoneyFixture.dinar])
    let form = try await expenseForm(context)
    for (currency, zero, smallest) in [(MoneyFixture.euro, "0.00", "0.01"), (MoneyFixture.yen, "0", "1"), (MoneyFixture.dinar, "0.000", "0.001")] {
      form.select(currency)
      form.amountText = zero
      #expect(form.amount == .failure(.notAboveZero))
      #expect(form.amountIssue == MoneyLabels.amountIssue(.notAboveZero, currency: currency, format: form.format))
      #expect(!form.canSave)
      form.amountText = smallest
      #expect(form.amount == .success(1))
    }
    form.amountText = "-0.01"
    #expect(form.amount == .failure(.negative))
    #expect(await form.save() == nil)
    #expect(try await MoneyFixture.expenseEntries(context).isEmpty)
  }

  @Test("should hold an expense to the ceiling in each currency's places")
  func holdsExpensesToTheCeiling() async throws {
    let context = try await MoneyFixture.context(budgets: [MoneyFixture.euro, MoneyFixture.yen, MoneyFixture.dinar])
    let form = try await expenseForm(context)
    form.amountText = "9,999,999,999.99"
    #expect(form.amount == .success(999_999_999_999))
    form.amountText = "10,000,000,000"
    #expect(form.amount == .failure(.aboveMaximum(maximumMinor: 999_999_999_999)))
    #expect(!form.canSave)
    form.amountText = "99999999999999"
    #expect(form.amount == .failure(.aboveMaximum(maximumMinor: 999_999_999_999)))
    form.amountText = "99999999999999999999999"
    #expect(form.amount == .failure(.aboveMaximum(maximumMinor: 999_999_999_999)), "an amount past 64 bits is named by the ceiling, not as unreadable")
    #expect(form.amountIssue?.contains(MoneyText.formatted(999_999_999_999, MoneyFixture.euro, locale: MoneyFixture.english)) == true)
    #expect(form.amountIssue?.contains("€9,999,999,999.99") == true)

    form.select(MoneyFixture.yen)
    form.amountText = "9,999,999,999"
    #expect(form.amount == .success(9_999_999_999))
    form.amountText = "10,000,000,000"
    #expect(form.amount == .failure(.aboveMaximum(maximumMinor: 9_999_999_999)))

    form.select(MoneyFixture.dinar)
    form.amountText = "9,999,999,999.999"
    #expect(form.amount == .success(9_999_999_999_999))
    form.amountText = "10,000,000,000.000"
    #expect(form.amount == .failure(.aboveMaximum(maximumMinor: 9_999_999_999_999)))
  }

  @Test("should name a space of any width in words instead of quoting it, and still read the grouping of a locale that uses one")
  func namesSpaces() async throws {
    let context = try await MoneyFixture.context()
    let form = try await expenseForm(context)
    for typed in ["1 234", "1\u{00A0}234", "1\u{2009}234", "1\u{202F}234", "12 ", " 1 2"] {
      form.amountText = typed
      let expectsIssue = typed.trimmingCharacters(in: .whitespaces).contains { $0.isWhitespace }
      #expect((form.amountIssue != nil) == expectsIssue, "\(typed.unicodeScalars.map(\.value))")
      if expectsIssue {
        #expect(form.amountIssue?.contains("space") == true)
        #expect(form.amountIssue?.contains("“") == false, "no quoted invisible character")
      }
    }
    form.amountText = "1\u{200B}234"
    #expect(form.amountIssue?.contains("hidden") == true)
    form.amountText = "1x234"
    #expect(form.amountIssue?.contains("“x”") == true)

    let french = try await expenseForm(context, locale: Locale(identifier: "fr_FR"))
    french.amountText = "1\u{202F}234,50"
    #expect(french.amount == .success(123_450))
    french.amountText = "1 234,50"
    #expect(french.amount == .success(123_450))
  }

  @Test("should keep a saved zero expense editable but never let an edit move an amount to zero")
  func keepsAZeroExpenseEditable() async throws {
    let context = try await MoneyFixture.context()
    let free = try await MoneyFixture.expense(context, 0, note: "Free trial")
    let form = ExpenseForm(mode: .edit(free), options: try await MoneyFixture.options(context), context: context, locale: MoneyFixture.english)
    form.note = "Still free"
    #expect(form.canSave)

    let paid = try await MoneyFixture.expense(context, 500, note: "Paid")
    let paidForm = ExpenseForm(mode: .edit(paid), options: try await MoneyFixture.options(context), context: context, locale: MoneyFixture.english)
    paidForm.amountText = "0"
    #expect(paidForm.amount == .failure(.notAboveZero))
    #expect(!paidForm.canSave)
  }

  @Test("should refuse a zero or absurd subscription amount, and keep a saved zero one editable")
  func holdsSubscriptions() async throws {
    let context = try await MoneyFixture.context()
    let form = SubscriptionForm(options: try await MoneyFixture.options(context), context: context, locale: MoneyFixture.english)
    form.name = "Music"
    form.amountText = "0"
    #expect(form.amount == .failure(.notAboveZero))
    #expect(!form.canSave)
    form.amountText = "99999999999999"
    #expect(form.amount == .failure(.aboveMaximum(maximumMinor: 999_999_999_999)))
    #expect(!form.canSave)
    form.amountText = "11.99"
    #expect(form.canSave)
  }

  @Test("should refuse a zero or absurd goal target")
  func holdsGoals() async throws {
    let world = try await SavingsWorld(goals: [])
    let form = GoalForm(currency: MoneyFixture.euro, from: [MoneyFixture.euro], today: TestClock.day0, context: world.context, locale: MoneyFixture.english)
    form.name = "Bike"
    form.targetText = "0"
    #expect(form.target == .failure(.notAboveZero))
    #expect(!form.canSave)
    form.targetText = "99999999999999"
    #expect(!form.canSave)
    form.targetText = "500"
    #expect(form.canSave)
  }

  @Test("should show a trip sharing a day with another while the dates are typed, and clear it once they part")
  func showsTripOverlapLive() async throws {
    let context = try await MoneyFixture.context()
    try await BudgetFixture.create(context, BudgetFixture.trip("Lisbon", from: 10, through: 16))
    let form = try await BudgetFixture.form(context)
    form.kind = .trip
    form.name = "Porto"
    form.limitText = "400"
    form.from = TestClock.day(14)
    form.through = TestClock.day(18)
    #expect(form.overlappingTrip?.record.name == "Lisbon")
    #expect(form.datesIssue?.contains("Lisbon") == true)
    #expect(!form.canSave)
    form.from = TestClock.day(16)
    #expect(form.datesIssue != nil, "the last shared day counts")
    form.from = TestClock.day(17)
    #expect(form.overlappingTrip == nil)
    #expect(form.datesIssue == nil)
    #expect(form.canSave)
    form.from = TestClock.day(5)
    form.through = TestClock.day(10)
    #expect(form.datesIssue != nil, "the first shared day counts")
    form.through = TestClock.day(9)
    #expect(form.datesIssue == nil)
  }

  @Test("should not count a trip against itself when its own dates are edited")
  func ignoresItself() async throws {
    let context = try await MoneyFixture.context()
    let id = try await BudgetFixture.create(context, BudgetFixture.trip("Lisbon", from: 10, through: 16))
    let form = try await BudgetFixture.form(context, editing: id)
    form.through = TestClock.day(18)
    #expect(form.overlappingTrip == nil)
  }

  @Test("should keep the refund visible in the list, the detail and the form after the amount of a partly refunded expense is edited")
  func keepsRefundAfterAnEdit() async throws {
    let context = try await MoneyFixture.context()
    let expense = try await MoneyFixture.expense(context, 3200, note: "Pet shop")
    let refund = RefundModel(expense: expense, context: context, locale: MoneyFixture.english)
    refund.mode = .partial
    refund.amountText = "10"
    #expect(await refund.save())

    let refunded = try #require(try await MoneyFixture.expenseEntries(context).first?.record)
    let form = ExpenseForm(mode: .edit(refunded), options: try await MoneyFixture.options(context), context: context, locale: MoneyFixture.english)
    #expect(form.refundNote?.contains("€10.00") == true)
    form.amountText = "5"
    #expect(await form.save() == expense.id)

    let list = OverviewModel(context: context)
    let listRunning = Task { await list.run() }
    defer { listRunning.cancel() }
    let listing = try await MoneyFixture.loaded(list.list.listing, "the edited row") { $0.rows.items.first?.expense.amountMinor == 500 }
    #expect(listing.rows.items.first?.refund == .partial(refundedMinor: 1000))

    let detail = ExpenseDetailModel(id: expense.id, context: context)
    let running = Task { await detail.run() }
    defer { running.cancel() }
    try await TestClock.until("the edited detail") { detail.expense?.amountMinor == 500 && detail.book.state.value != nil }
    #expect(detail.refund == listing.rows.items.first?.refund, "the list and the detail say the same")
    #expect(detail.amountBeforeRefund == nil, "the amount is no longer what the refund left")

    let again = ExpenseForm(mode: .edit(try #require(detail.expense)), options: try await MoneyFixture.options(context), context: context, locale: MoneyFixture.english)
    #expect(again.refundNote?.contains("€10.00") == true)
  }

  @Test("should total the refunds on both sides of an amount edit")
  func totalsRefundsAcrossAnEdit() async throws {
    let context = try await MoneyFixture.context()
    let expense = try await MoneyFixture.expense(context, 3200, note: "Pet shop")
    let id = expense.id
    _ = try await context.writer.write { moment, transaction in try ExpenseEdits.refund(id, amount: .partial(1000), at: moment, in: &transaction) }
    _ = try await context.writer.write { moment, transaction in try ExpenseEdits.update(id, at: moment, in: &transaction) { $0.amountMinor = 900 } }
    _ = try await context.writer.write { moment, transaction in try ExpenseEdits.refund(id, amount: .partial(100), at: moment, in: &transaction) }
    let detail = ExpenseDetailModel(id: id, context: context)
    let running = Task { await detail.run() }
    defer { running.cancel() }
    try await TestClock.until("the detail") { detail.expense?.amountMinor == 800 && detail.book.state.value != nil }
    #expect(detail.refund == .partial(refundedMinor: 1100))
    #expect(detail.amountBeforeRefund == 900, "only the refunds after the edit lead to the amount before them")
  }

  @Test("should show no refund for an expense that was never refunded")
  func showsNoRefundWithoutOne() async throws {
    let context = try await MoneyFixture.context()
    let expense = try await MoneyFixture.expense(context, 2000)
    let detail = ExpenseDetailModel(id: expense.id, context: context)
    let running = Task { await detail.run() }
    defer { running.cancel() }
    try await TestClock.until("the detail") { detail.expense != nil && detail.book.state.value != nil }
    #expect(detail.refund == nil)
  }

  @Test("should suggest the decimal separator for an amount that uses the grouping one for its decimals")
  func suggestsTheDecimalSeparator() {
    let english = AmountFormat(locale: MoneyFixture.english)
    let issue = { (typed: String, currency: CurrencyCode) in MoneyLabels.amountIssue(.misplacedGrouping, typed: typed, currency: currency, format: english) }
    #expect(issue("12,50", MoneyFixture.euro) == String(localized: "Use “\(".")” for decimals: \("12.50")", table: "Money"))
    #expect(issue("0,01", MoneyFixture.euro).contains("0.01"))
    let grouping = issue("1,2,3", MoneyFixture.euro)
    #expect(issue("12,50", MoneyFixture.yen) == grouping, "the yen has no decimals")
    #expect(issue("12,5000", MoneyFixture.euro) == grouping)
  }

  @Test("should refuse a budget limit of zero, as setup does, and keep a saved one editable")
  func refusesAZeroLimit() async throws {
    let context = try await MoneyFixture.context()
    let form = try await BudgetFixture.form(context, editing: MoneyFixture.main)
    form.limitText = "0"
    #expect(form.limitIssue == String(localized: "Enter a limit above zero, or leave it empty.", table: "Money") && !form.canSave)

    let zero = try await MoneyFixture.context(limitMinor: 0)
    let saved = try await BudgetFixture.form(zero, editing: MoneyFixture.main)
    saved.name = "Everyday"
    #expect(saved.limitIssue == nil && saved.canSave)
  }
}
