import Foundation
import ShadowCore
import ShadowStore

struct UITestExpense: Sendable {
  let key: String
  let date: LocalDate
  let minute: Int
  let amountMinor: Int64
  let currency: CurrencyCode
  let category: CategoryKey
  var merchant: String?
  var note: String?
  /// Returned the next day at ten, through `ExpenseEdits.refund`.
  var refundedMinor: Int64 = 0
  var fromSavingsMinor: Int64?
  var goal: UUID?

  var netMinor: Int64 { amountMinor - refundedMinor }
}

struct UITestBudget: Sendable {
  let id: UUID
  let name: String
  let currency: CurrencyCode
  let limitMinor: Int64
  let period: BudgetPeriodKind
  let createdOn: LocalDate
}

struct UITestGoal: Sendable {
  let id: UUID
  let draft: GoalDraft
  let createdOn: LocalDate
}

struct UITestPreset: Sendable {
  let id: UUID
  let draft: ExpensePresetDraft
}

struct UITestCategory: Sendable {
  let key: CategoryKey
  let label: String
  let essential: Bool
  let on: LocalDate
}

/// A close as `BudgetCloses.close` would write it on the first day the period may close.
struct UITestClose: Sendable {
  let budget: UUID
  let period: BudgetPeriod
  let day: LocalDate
  let depositedMinor: Int64
  let rate: DecimalText?
  let spentMinor: Int64
  let limitMinor: Int64
  let medianExpenseMinor: Int64?
}

/// A scenario's money, planned in full before it is written: the account opens on `start` with Home's limit, and every other record is written at its
/// own minute. Closes are judged from the plan by the rules `BudgetCloseReads` applies, so the seed holds a close for every period that may close by the
/// anchor and the closer finds only what the scenario leaves open on purpose.
struct UITestMoney: Sendable {
  static let closeMinute = 600

  let home: CurrencyCode
  let homeLimitMinor: Int64
  let start: LocalDate
  var expenses = [UITestExpense]()
  var rates = [FxRateRecord]()
  var budgets = [UITestBudget]()
  var goals = [UITestGoal]()
  var presets = [UITestPreset]()
  var categories = [UITestCategory]()
  var subscriptions = [SubscriptionRecord]()
  var closes = [UITestClose]()

  init(home: CurrencyCode, homeLimitMinor: Int64, start: LocalDate) {
    self.home = home
    self.homeLimitMinor = homeLimitMinor
    self.start = start
  }

  mutating func rate(_ base: CurrencyCode, on date: LocalDate, _ text: String) {
    guard let rate = DecimalText(text) else { preconditionFailure("\(text) is a canonical decimal") }
    rates.append(FxRateRecord(base: base, quote: home, date: date, rate: rate))
  }

  mutating func addDefaultPresets(_ ids: UITestIDs) {
    guard let food = CategoryKey("food") else { preconditionFailure("food is a built-in category") }
    presets += [
      UITestPreset(id: ids.record(.preset, "coffee"), draft: ExpensePresetDraft(name: "Coffee", unitMinor: 350, currency: home, category: food, tap: .known(.logNow))),
      UITestPreset(
        id: ids.record(.preset, "shawarma"), draft: ExpensePresetDraft(name: "Shawarma", unitMinor: 800, currency: home, category: food, tap: .known(.asksQuantity))),
    ]
  }

  mutating func refund(_ key: String, _ minor: Int64) {
    guard let index = expenses.firstIndex(where: { $0.key == key }) else { preconditionFailure("the scenario plans an expense \(key)") }
    expenses[index].refundedMinor = minor
  }

  /// The budget each expense counts in, as `BudgetAssignment` derives it without overrides: a trip in its currency holding its date, a monthly budget in
  /// its currency, else Home.
  func countsIn(_ expense: UITestExpense) -> UUID {
    if let trip = budgets.first(where: { budget in
      guard case .trip(let from, let through) = budget.period else { return false }
      return budget.currency == expense.currency && from <= expense.date && expense.date <= through
    }) {
      return trip.id
    }
    if expense.currency != home, let monthly = budgets.first(where: { $0.period == .monthly && $0.currency == expense.currency }) { return monthly.id }
    return HomeBudget.id
  }

  /// Closes the months from `first` through `last` of a monthly budget, oldest first; the budget must have been created on `first`.
  mutating func closeMonths(of budget: UUID, currency: CurrencyCode, limitMinor: Int64, from first: LocalDate, through last: LocalDate) throws(CalendarError) {
    var spends = [Int64]()
    var month = first
    while month <= last {
      guard let span = DateSpan.month(of: month), let next = month.adding(months: 1) else { throw .dateOutOfRange }
      let close = try judge(budget, currency: currency, limitMinor: limitMinor, period: BudgetPeriod(span: span), prior: spends)
      closes.append(close)
      spends.append(close.spentMinor)
      month = next
    }
  }

  mutating func closeHome(through last: LocalDate) throws(CalendarError) {
    try closeMonths(of: HomeBudget.id, currency: home, limitMinor: homeLimitMinor, from: start, through: last)
  }

  mutating func closeTrip(_ trip: UITestBudget) throws(CalendarError) {
    guard case .trip(let from, let through) = trip.period, let span = DateSpan(start: from, end: through) else { throw .dateOutOfRange }
    closes.append(try judge(trip.id, currency: trip.currency, limitMinor: trip.limitMinor, period: BudgetPeriod(span: span), prior: nil))
  }

  /// `prior` is the spending of the closed months before a monthly period, nil for a trip.
  private func judge(_ budget: UUID, currency: CurrencyCode, limitMinor: Int64, period: BudgetPeriod, prior: [Int64]?) throws(CalendarError) -> UITestClose {
    guard let day = period.end.adding(days: BudgetThresholds.closeGraceDays + 1) else { throw .dateOutOfRange }
    let counted = expenses.filter { period.span.contains($0.date) && countsIn($0) == budget }
    precondition(counted.allSatisfy { $0.currency == currency }, "a scenario's expenses are in the currency of the budget they count in")
    let spent = counted.reduce(Int64(0)) { $0 + $1.netMinor }
    let typical = prior.flatMap { $0.count >= BudgetThresholds.calibrationMonths ? BudgetHistory.median(Array($0.suffix(BudgetThresholds.typicalMonths))) : nil }
    var amount: Int64 = 0
    var rate: DecimalText?
    if spent <= limitMinor, let typical {
      let reference = min(limitMinor, Int64(clamping: Exact.roundHalfUp(Int128(typical) * Int128(SavingsRules.referenceThousandths), 1000)))
      let used = currency == home ? nil : rates.filter { $0.base == currency && $0.date <= day }.max { $0.date < $1.date }?.rate
      if reference > spent, case .converted(let minor) = HomeConverter.convert(MoneyAmount(amountMinor: reference - spent, currency: currency), home: home, rate: used),
        minor > 0
      {
        amount = minor
        rate = used
      }
    }
    return UITestClose(
      budget: budget, period: period, day: day, depositedMinor: amount, rate: rate, spentMinor: spent, limitMinor: limitMinor,
      medianExpenseMinor: BudgetHistory.median(counted.map(\.netMinor).filter { $0 > 0 }))
  }

  /// Opens the account as onboarding does, then adds every other step to `timeline`.
  func add(to timeline: inout SeedTimeline, ids: UITestIDs) {
    let home = home
    let limit = homeLimitMinor
    timeline.at(start, 420) { moment, transaction in
      let settings = AccountSettingsRecord(
        defaultCurrency: home, enabledCurrencies: [home, UITestContent.kroner], timeZone: AccrueUITestScenario.timeZoneIdentifier)
      try settings.create(in: &transaction)
      try HomeBudget.ensure(on: moment.today, in: &transaction)
      try BudgetEdits.update(HomeBudget.id, today: moment.today, in: &transaction) { $0.limitMinor = limit }
    }
    for rate in rates { timeline.at(rate.date, 300) { _, transaction in try rate.create(in: &transaction) } }
    for budget in budgets {
      timeline.at(budget.createdOn, 425) { moment, transaction in
        let draft = BudgetDraft(name: budget.name, currency: budget.currency, limitMinor: budget.limitMinor, period: budget.period)
        try BudgetEdits.create(draft, id: budget.id, today: moment.today, in: &transaction)
      }
    }
    for category in categories {
      timeline.at(category.on, 430) { _, transaction in try CategoryEdits.setEssential(category.key, category.essential, label: category.label, in: &transaction) }
    }
    for goal in goals { timeline.at(goal.createdOn, 1200) { moment, transaction in try GoalEdits.create(goal.draft, id: goal.id, today: moment.today, in: &transaction) } }
    for preset in presets {
      timeline.at(start, 435) { _, transaction in try ExpensePresetEdits.create(preset.draft, id: preset.id, in: &transaction) }
    }
    for subscription in subscriptions { timeline.at(start, 440) { _, transaction in try subscription.create(in: &transaction) } }
    addExpenses(to: &timeline, ids: ids)
    for close in closes {
      timeline.at(close.day, Self.closeMinute) { _, transaction in
        let frozen = PeriodClose(
          depositedMinor: close.depositedMinor, currency: home, rate: close.rate, closedOn: close.day, spentMinor: close.spentMinor, limitMinor: close.limitMinor,
          medianExpenseMinor: close.medianExpenseMinor)
        try PeriodCloseRecord(budget: close.budget, periodStart: close.period.start, close: frozen).create(in: &transaction)
      }
    }
  }

  private func addExpenses(to timeline: inout SeedTimeline, ids: UITestIDs) {
    for sample in expenses {
      let id = ids.record(.expense, sample.key)
      timeline.at(sample.date, sample.minute) { moment, transaction in
        let record = ExpenseRecord(
          id: id, amountMinor: sample.amountMinor, currency: sample.currency, occurredOn: sample.date, category: sample.category, merchant: sample.merchant,
          note: sample.note, fromSavingsMinor: sample.fromSavingsMinor, goal: sample.goal, loggedAtMillis: moment.instantMillis)
        try ExpenseEdits.create(record, today: moment.today, in: &transaction)
      }
      guard sample.refundedMinor > 0, let refundDay = sample.date.adding(days: 1) else { continue }
      let change = ids.record(.refund, sample.key)
      timeline.at(refundDay, 600) { moment, transaction in
        try ExpenseEdits.refund(id, amount: .partial(sample.refundedMinor), changeID: change, at: moment, in: &transaction)
      }
    }
  }
}
