import Foundation
import ShadowCore
import ShadowStore
import ShadowText

public enum InsightReadClass: String, CaseIterable, Sendable {
  case budgets
  case savings
  case subscriptions
  case expenses
}

/// What one assembly put in front of the model.
public struct InsightAssembly: Sendable, Equatable {
  public let context: OrderedJSON
  public let windowStart: LocalDate?
  public let dataClasses: [InsightReadClass]
  public let targets: [InsightSuggestionKind: Set<String>]
}

/// The owner's money as the model reads it: totals from the read models, and each expense without its note or receipt, which are never sent.
public struct InsightAssembler: Sendable {
  /// Trailing windows, in days, tried in turn when every expense does not fit the budget.
  static let windows = [365, 180, 90, 30, 14, 7]
  public static let defaultBudget = 200_000

  let store: VaultStore
  /// The longest user prompt, in UTF-16 units, the assembly may produce.
  let budget: Int

  public init(store: VaultStore, budget: Int = InsightAssembler.defaultBudget) {
    self.store = store
    self.budget = budget
  }

  /// Every expense when they fit, otherwise the widest trailing window ending on `today` that does.
  public func assemble(question: String, today: LocalDate) async throws(InsightError) -> InsightAssembly {
    let rows: InsightRows
    do {
      rows = try await store.read { transaction in try InsightRows(transaction, today: today) }
    } catch {
      throw .converting(error)
    }
    var units = 0
    for window in [nil] + Self.windows.map(Optional.some) {
      let assembly = rows.assembly(from: window.flatMap { today.adding(days: -$0) })
      units = InsightPrompt.user(question: question, context: assembly.context).utf16.count
      if units <= budget { return assembly }
    }
    throw .contextTooLarge(units: units, budget: budget)
  }
}

private struct InsightRows: Sendable {
  let today: LocalDate
  let home: CurrencyCode?
  let expenses: [(date: LocalDate, row: OrderedJSON)]
  let sections: [InsightReadClass: [OrderedJSON]]
  let targets: [InsightSuggestionKind: Set<String>]

  init(_ transaction: ReadTransaction, today: LocalDate) throws(AccrueReadError) {
    let money = try MoneyBook.load(from: transaction)
    let savings = try SavingsBook.load(from: transaction)
    let budgets: BudgetStandings?
    let overview: SavingsOverview?
    do throws(FinanceError) {
      budgets = try BudgetStandings.make(savings.budgets, today: today)
      overview = try SavingsOverview.make(savings, today: today)
    } catch {
      throw .finance(error)
    }
    let goals = savings.goals.filter { $0.state == .known(.active) }
    let labels = Dictionary(money.categoryRecords.map { ($0.categoryKey, $0.label) }) { first, _ in first }
    self.today = today
    home = money.home
    expenses = money.expenses.sorted { ($0.occurredOn, $0.loggedAtMillis) < ($1.occurredOn, $1.loggedAtMillis) }.map { expense in
      let category = money.category(of: expense)
      let row = JSONRow().put("date", expense.occurredOn.isoString).put("amount", Self.amount(expense.amountMinor, expense.currency)).put("currency", expense.currency.code)
        .put("homeAmount", money.home.flatMap { home in money.converter?.homeAmount(of: expense).minor.map { Self.amount($0, home) } })
        .put("categoryId", category.key).put("category", labels[category] ?? category.key).put("merchant", expense.merchant)
        .put("budgetId", savings.budgets.assignments.assignments[expense.id]?.budget.lowercasedString)
      return (expense.occurredOn, .object(row.object))
    }
    sections = [
      .budgets: (budgets?.budgets ?? []).map(Self.budget), .subscriptions: money.subscriptions.map { Self.subscription($0, confirmations: money.confirmations) },
      .savings: overview.map { [Self.savings($0)] + goals.map(Self.goal) } ?? [],
    ]
    targets = [
      .adjustBudget: Set((budgets?.budgets ?? []).map { $0.id.lowercasedString }), .reviewSubscription: Set(money.subscriptions.map { $0.id.lowercasedString }),
      .adjustGoal: Set(goals.map { $0.id.lowercasedString }), .reviewCategory: Set(money.categoryKeys.map(\.key)),
    ]
  }

  func assembly(from start: LocalDate?) -> InsightAssembly {
    var rows = sections
    rows[.expenses] = expenses.filter { expense in start.map { expense.date >= $0 } ?? true }.map(\.row)
    let profile = JSONRow().put("today", today.isoString).put("homeCurrency", home?.code).put("expensesFrom", start?.isoString).object
    let present = InsightReadClass.allCases.filter { rows[$0]?.isEmpty == false }
    return InsightAssembly(
      context: .object(OrderedJSONObject([(key: "profile", value: .object(profile))] + present.map { (key: $0.rawValue, value: .array(rows[$0] ?? [])) })),
      windowStart: start, dataClasses: present, targets: targets)
  }

  private static func budget(_ standing: BudgetPeriodStanding) -> OrderedJSON {
    let currency = standing.budget.currency
    let isTrip = standing.budget.record.period != .monthly
    return .object(
      JSONRow().put("id", standing.id.lowercasedString).put("name", standing.budget.isHome ? "Home" : standing.budget.record.name).put("kind", isTrip ? "trip" : "monthly")
        .put("currency", currency.code).put("from", standing.period.start.isoString).put("through", standing.period.end.isoString)
        .put("limit", standing.limitMinor.map { amount($0, currency) }).put("spent", amount(standing.spend.spentMinor, currency))
        .put("left", standing.leftMinor.map { amount($0, currency) }).put("projected", standing.projectedMinor.map { amount($0, currency) }).object)
  }

  private static func subscription(_ subscription: SubscriptionRecord, confirmations: [CycleConfirmation]) -> OrderedJSON {
    let next = subscription.active ? try? SubscriptionSchedule(subscription: subscription, confirmations: confirmations).nextDue : nil
    return .object(
      JSONRow().put("id", subscription.id.lowercasedString).put("name", subscription.name).put("amount", amount(subscription.amountMinor, subscription.currency))
        .put("currency", subscription.currency.code).put("frequency", subscription.frequency.rawValue).put("everyDays", subscription.customIntervalDays)
        .put("categoryId", subscription.category.key).put("active", subscription.active).put("nextDue", next?.isoString).object)
  }

  private static func savings(_ overview: SavingsOverview) -> OrderedJSON {
    .object(JSONRow().put("entity", "balance").put("amount", amount(overview.balance.balanceMinor, overview.home)).put("currency", overview.home.code).object)
  }

  private static func goal(_ goal: SavingsGoalRecord) -> OrderedJSON {
    .object(
      JSONRow().put("entity", "goal").put("id", goal.id.lowercasedString).put("name", goal.name).put("target", amount(goal.targetMinor, goal.currency))
        .put("currency", goal.currency.code).put("targetDate", goal.targetDate?.isoString).object)
  }

  /// `minor` as a decimal in whole units, so the model never has to know a currency's minor units.
  static func amount(_ minor: Int64, _ currency: CurrencyCode) -> String {
    guard let exponent = try? ISO4217.exponent(of: currency), exponent > 0 else { return String(minor) }
    let digits = String(minor.magnitude)
    let padded = String(repeating: "0", count: max(0, exponent + 1 - digits.count)) + digits
    return (minor < 0 ? "-" : "") + padded.dropLast(exponent) + "." + padded.suffix(exponent)
  }
}

private struct JSONRow {
  private var pairs: [(key: String, value: OrderedJSON)] = []

  var object: OrderedJSONObject { OrderedJSONObject(pairs) }

  func put(_ key: String, _ value: String?) -> JSONRow { adding(key, value.map(OrderedJSON.string) ?? .null) }
  func put(_ key: String, _ value: Int?) -> JSONRow { adding(key, value.map { OrderedJSON.int(Int64($0)) } ?? .null) }
  func put(_ key: String, _ value: Bool) -> JSONRow { adding(key, .bool(value)) }

  private func adding(_ key: String, _ value: OrderedJSON) -> JSONRow {
    var row = self
    row.pairs.append((key: key, value: value))
    return row
  }
}
