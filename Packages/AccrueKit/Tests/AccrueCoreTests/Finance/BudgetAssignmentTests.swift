import Foundation
import ShadowCore
import ShadowStore
import Testing

@testable import AccrueCore

@Suite("Budget assignment", TestTimeLimit.quick)
struct BudgetAssignmentTests {
  private typealias F = BudgetFixture

  private static let created = F.date("2026-11-01")
  private static let euros = BudgetRecord(id: MoneyReadsFixture.mainID, currency: F.eur, period: .monthly, createdOn: created)
  private static let dollars = BudgetRecord(id: F.id(1), name: "Dollars", currency: F.usd, limitMinor: 1, period: .monthly, createdOn: created)
  private static let lisbon = trip(2, "Lisbon", F.eur, from: "2026-12-10", through: "2026-12-20")
  private static let gone = BudgetRecord(id: F.id(3), name: "Gone", currency: F.gbp, limitMinor: 1, period: .monthly, createdOn: created)
  private static let kyoto = trip(4, "Kyoto", F.jpy, from: "2026-12-10", through: "2026-12-20")
  private static let subscription = F.id(40)

  private static let budgets = Budgets(F.entries([(euros, false), (dollars, false), (lisbon, false), (gone, true), (kyoto, false)]))

  private static func trip(_ number: Int, _ name: String, _ currency: CurrencyCode, from: String, through: String) -> BudgetRecord {
    BudgetRecord(id: F.id(number), name: name, currency: currency, limitMinor: 1, period: .trip(from: F.date(from), through: F.date(through)), createdOn: created)
  }

  private static func assign(
    _ currency: CurrencyCode, on date: String, spending: BudgetAssignment.Spending = .expense, override: UUID? = nil, among budgets: Budgets = Self.budgets
  ) -> BudgetAssignment? {
    BudgetAssignment.assign(currency: currency, occurredOn: F.date(date), spending: spending, override: override, among: budgets)
  }

  private static func expense(_ number: Int, _ currency: CurrencyCode, on date: String, budget: UUID? = nil, cycleOf subscription: UUID? = nil) throws -> ExpenseRecord {
    let category = try AccrueStoreFixture.category("food")
    return ExpenseRecord(
      id: FinanceFixture.expenseID(number), amountMinor: 100, currency: currency, occurredOn: F.date(date), category: category, budget: budget,
      cycle: subscription.map { ExpenseCycleSeed(subscription: $0, amountMinor: 100, occurredOn: F.date(date), category: category) }, loggedAtMillis: 1)
  }

  private static func subscription(_ currency: CurrencyCode = F.usd, budget: UUID?) throws -> SubscriptionRecord {
    SubscriptionRecord(
      id: subscription, name: "Gym", amountMinor: 100, currency: currency, frequency: .known(.monthly), billingDay: 1, anchorOn: created,
      category: try AccrueStoreFixture.category("subs"), budget: budget)
  }

  @Test func shouldAssignByOverrideThenTripThenMonthlyBudgetAlwaysInTheExpensesOwnCurrency() {
    #expect(Self.assign(F.eur, on: "2026-12-12", override: Self.euros.id) == BudgetAssignment(budget: Self.euros.id, reason: .expenseOverride))
    #expect(Self.assign(F.eur, on: "2026-12-12") == BudgetAssignment(budget: Self.lisbon.id, reason: .trip))
    #expect(Self.assign(F.eur, on: "2026-12-10")?.budget == Self.lisbon.id)
    #expect(Self.assign(F.eur, on: "2026-12-20")?.budget == Self.lisbon.id)
    #expect(Self.assign(F.eur, on: "2026-12-21") == BudgetAssignment(budget: Self.euros.id, reason: .monthly))
    #expect(Self.assign(F.usd, on: "2026-12-12") == BudgetAssignment(budget: Self.dollars.id, reason: .monthly), "a trip takes only its own currency")
    #expect(Self.assign(F.jpy, on: "2026-12-12") == BudgetAssignment(budget: Self.kyoto.id, reason: .trip))
  }

  @Test func shouldCountAnExpenseNoBudgetOfItsCurrencyCoversInNone() {
    #expect(Self.assign(F.gbp, on: "2026-12-12") == nil, "the pound budget is deleted")
    #expect(Self.assign(F.jpy, on: "2026-12-21") == nil, "yen have only a trip, and it is over")
    #expect(Self.assign(F.jpy, on: "2026-12-12", spending: .subscriptionCharge(override: nil)) == nil, "a trip never takes a charge")
    #expect(Self.assign(F.eur, on: "2026-12-12", among: Budgets(F.entries([]))) == nil)
  }

  @Test func shouldIgnoreAnOverrideNamingABudgetInAnotherCurrency() throws {
    #expect(Self.assign(F.usd, on: "2026-12-12", override: Self.euros.id) == BudgetAssignment(budget: Self.dollars.id, reason: .monthly))
    #expect(Self.assign(F.usd, on: "2026-12-12", override: Self.lisbon.id) == BudgetAssignment(budget: Self.dollars.id, reason: .monthly), "though the trip holds the date")
    #expect(Self.assign(F.gbp, on: "2026-12-12", override: Self.dollars.id) == nil, "never a stand-in for a currency without a budget")
    let cycle = try Self.expense(1, F.usd, on: "2026-12-12", cycleOf: Self.subscription)
    let toEuros = [Self.subscription: try Self.subscription(budget: Self.euros.id)]
    #expect(BudgetAssignment.assign(cycle, subscriptions: toEuros, among: Self.budgets) == BudgetAssignment(budget: Self.dollars.id, reason: .monthly))
  }

  @Test func shouldSkipAnOverrideThatIsDeletedUnknownOrATripNotHoldingTheDate() {
    #expect(Self.assign(F.gbp, on: "2026-12-12", override: Self.gone.id) == nil)
    #expect(Self.assign(F.usd, on: "2026-12-21", override: F.id(99)) == BudgetAssignment(budget: Self.dollars.id, reason: .monthly))
    #expect(Self.assign(F.eur, on: "2026-12-21", override: Self.lisbon.id) == BudgetAssignment(budget: Self.euros.id, reason: .monthly))
  }

  @Test func shouldNeverCountASubscriptionsChargeInATripUnlessAnOverrideNamesIt() throws {
    let charge = BudgetAssignment.Spending.subscriptionCharge(override: nil)
    #expect(Self.assign(F.eur, on: "2026-12-12", spending: charge) == BudgetAssignment(budget: Self.euros.id, reason: .monthly))
    #expect(
      Self.assign(F.eur, on: "2026-12-12", spending: .subscriptionCharge(override: Self.lisbon.id)) == BudgetAssignment(budget: Self.lisbon.id, reason: .subscriptionOverride))
    #expect(Self.assign(F.eur, on: "2026-12-12", spending: charge, override: Self.lisbon.id) == BudgetAssignment(budget: Self.lisbon.id, reason: .expenseOverride))
  }

  @Test func shouldCountACycleExpenseWhereItsSubscriptionSaysUnlessItHasItsOwnOverride() throws {
    let subscriptions = [Self.subscription: try Self.subscription(F.eur, budget: Self.lisbon.id)]
    let assign = { (expense: ExpenseRecord, subscriptions: [UUID: SubscriptionRecord]) in BudgetAssignment.assign(expense, subscriptions: subscriptions, among: Self.budgets) }
    let cycle = try Self.expense(1, F.eur, on: "2026-12-12", cycleOf: Self.subscription)
    #expect(assign(cycle, subscriptions) == BudgetAssignment(budget: Self.lisbon.id, reason: .subscriptionOverride))
    let own = try Self.expense(2, F.eur, on: "2026-12-12", budget: Self.euros.id, cycleOf: Self.subscription)
    #expect(assign(own, subscriptions) == BudgetAssignment(budget: Self.euros.id, reason: .expenseOverride))
    let deadOwn = try Self.expense(3, F.eur, on: "2026-12-12", budget: Self.gone.id, cycleOf: Self.subscription)
    #expect(assign(deadOwn, subscriptions)?.reason == .subscriptionOverride)
    let manual = try Self.expense(4, F.eur, on: "2026-12-12")
    #expect(assign(manual, subscriptions)?.reason == .trip, "only a cycle's expense follows its subscription")
    #expect(assign(cycle, [Self.subscription: try Self.subscription(F.eur, budget: Self.gone.id)]) == BudgetAssignment(budget: Self.euros.id, reason: .monthly))
    #expect(assign(cycle, [:])?.reason == .monthly, "an unknown subscription has no override")
  }

  @Test func shouldPickTheSameBudgetOnEveryDeviceWhenMergedBudgetsCollide() {
    let porto = BudgetRecord(
      id: F.id(0), name: "Porto", currency: F.eur, limitMinor: 1, period: .trip(from: F.date("2026-12-15"), through: F.date("2026-12-25")),
      createdOn: F.date("2026-11-05"))
    let earlier = BudgetRecord(id: F.id(9), name: "More", currency: F.usd, limitMinor: 1, period: .monthly, createdOn: F.date("2026-10-01"))
    let sameDay = BudgetRecord(id: F.id(0), name: "Same day", currency: F.usd, limitMinor: 1, period: .monthly, createdOn: Self.created)
    for records in [[Self.euros, Self.lisbon, porto], [porto, Self.lisbon, Self.euros]] {
      let budgets = Budgets(F.entries(records.map { ($0, false) }))
      #expect(Self.assign(F.eur, on: "2026-12-16", among: budgets)?.budget == Self.lisbon.id, "the trip created first wins")
    }
    let budgets = Budgets(F.entries([(Self.dollars, false), (sameDay, false), (earlier, false)]))
    #expect(Self.assign(F.usd, on: "2026-12-16", among: budgets)?.budget == earlier.id)
    #expect(budgets.live.map(\.id) == [earlier.id, sameDay.id, Self.dollars.id], "by the day each was created, then by id")
  }

  @Test func shouldOfferTheMonthlyCurrenciesAndThoseOfTheTripsCoveringTheDate() {
    #expect(Set(Self.budgets.currencies) == [F.eur, F.usd])
    #expect(Set(Self.budgets.currencies(on: F.date("2026-12-12"))) == [F.eur, F.usd, F.jpy])
    #expect(Self.budgets.currencies(on: F.date("2026-12-12")).last == F.jpy, "a trip's own currency after the monthly ones")
    #expect(Set(Self.budgets.currencies(on: F.date("2026-12-21"))) == [F.eur, F.usd])
  }

  @Test func shouldLoadTheLiveExpensesWithTheBudgetEachCountsIn() async throws {
    let store = try await F.store()
    let cycle = try Self.expense(1, F.usd, on: "2026-12-21", cycleOf: Self.subscription)
    let deleted = try Self.expense(2, F.usd, on: "2026-12-21")
    let dollars = try Self.expense(3, F.usd, on: "2026-12-21")
    let pounds = try Self.expense(4, F.gbp, on: "2026-12-21")
    _ = try await store.write { transaction in
      try BudgetEdits.create(F.monthly("Dollars", F.usd, limitMinor: 1), id: Self.dollars.id, today: Self.created, in: &transaction)
      try Self.subscription(budget: Self.dollars.id).create(in: &transaction)
      for expense in [cycle, deleted, dollars, pounds] { try expense.create(in: &transaction) }
      try ExpenseRecord.remove(deleted.ref, in: &transaction)
    }
    let loaded = try await store.read { transaction in try BudgetAssignments.load(from: transaction) }
    #expect(loaded.expenses.map(\.id) == [cycle.id, dollars.id, pounds.id])
    #expect(loaded.assignments[cycle.id]?.reason == .subscriptionOverride)
    #expect(loaded.assignments[pounds.id] == nil, "loaded, but counted nowhere")
    #expect(loaded.expenses(assignedTo: Self.dollars.id).map(\.id) == [cycle.id, dollars.id])
    #expect(loaded.expenses(assignedTo: MoneyReadsFixture.mainID).isEmpty)
  }
}
