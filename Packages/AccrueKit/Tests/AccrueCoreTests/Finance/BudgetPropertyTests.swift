import Foundation
import ShadowCore
import ShadowStore
import ShadowTestSupport
import Testing

@testable import AccrueCore

@Suite("Budget properties", TestTimeLimit.property)
struct BudgetPropertyTests {
  private typealias F = BudgetFixture

  private static let currencies = [F.eur, F.usd, F.jpy, F.gbp]
  private static let firstDay = F.date("2026-10-01")
  private static let today = F.date("2026-11-21")

  private static func day(_ generator: inout SeededGenerator, within days: Int = 120) -> LocalDate {
    firstDay.adding(days: generator.int(in: 0...days)) ?? firstDay
  }

  private static func randomBudget(_ number: Int, _ generator: inout SeededGenerator) -> BudgetRecord {
    let period: BudgetPeriodKind
    if generator.chance(0.5) {
      period = .monthly
    } else {
      let from = day(&generator)
      period = .trip(from: from, through: from.adding(days: generator.int(in: 0...20)) ?? from)
    }
    return BudgetRecord(
      id: F.id(number), name: "Budget \(number)", currency: generator.pick(from: currencies), limitMinor: 1, period: period, createdOn: day(&generator))
  }

  @Test func shouldCountEveryExpenseInOneLiveBudgetOfItsCurrencyThatHoldsItsDateOrInNone() throws {
    let category = try AccrueStoreFixture.category("food")
    try forAll(iterations: 300) { generator in
      var records = [(BudgetRecord, removed: Bool)]()
      if generator.chance(0.9) {
        records.append((BudgetRecord(id: MoneyReadsFixture.mainID, currency: F.eur, period: .monthly, createdOn: Self.firstDay), removed: generator.chance(0.1)))
      }
      for number in 0..<generator.int(in: 0...6) { records.append((Self.randomBudget(number, &generator), removed: generator.chance(0.25))) }
      let candidates = records.map(\.0.id) + [MoneyReadsFixture.mainID, F.id(99)]
      let subscriptions = Dictionary(
        uniqueKeysWithValues: (0..<3).map { number in
          (
            F.id(50 + number),
            SubscriptionRecord(
              id: F.id(50 + number), name: "Plan", amountMinor: 1, currency: F.usd, frequency: .known(.monthly), billingDay: 1, anchorOn: Self.firstDay,
              category: category, budget: generator.chance(0.6) ? generator.pick(from: candidates) : nil)
          )
        })
      let expenses = (0..<generator.int(in: 1...10)).map { number in
        let date = Self.day(&generator, within: 150)
        let subscription = generator.chance(0.4) ? F.id(50 + generator.int(in: 0...3)) : nil
        return ExpenseRecord(
          id: FinanceFixture.expenseID(number), amountMinor: 1, currency: generator.pick(from: Self.currencies), occurredOn: date, category: category,
          budget: generator.chance(0.4) ? generator.pick(from: candidates) : nil,
          cycle: subscription.map { ExpenseCycleSeed(subscription: $0, amountMinor: 1, occurredOn: date, category: category) }, loggedAtMillis: 1)
      }
      let budgets = Budgets(F.entries(records))
      let shuffled = Budgets(F.entries(generator.shuffled(records)))
      let assignments = BudgetAssignments(budgets: budgets, expenses: expenses, subscriptions: subscriptions)
      #expect(BudgetAssignments(budgets: shuffled, expenses: expenses, subscriptions: subscriptions).assignments == assignments.assignments)
      for expense in expenses {
        guard let assigned = assignments.assignments[expense.id] else {
          #expect(budgets.monthly(in: expense.currency) == nil, "only a currency without a monthly budget leaves an expense in none")
          continue
        }
        let live = try #require(budgets.budget(assigned.budget), "a deleted budget counts nothing")
        #expect(live.currency == expense.currency && live.covers(expense.occurredOn), "\(assigned) for \(expense.occurredOn)")
        if let own = expense.budget.flatMap(budgets.budget), own.currency == expense.currency, own.covers(expense.occurredOn) {
          #expect(assigned == BudgetAssignment(budget: own.id, reason: .expenseOverride))
        }
        if assigned.reason == .monthly { #expect(live.isMonthly) }
        if assigned.reason == .trip {
          #expect(expense.cycle == nil && !live.isMonthly, "a trip never takes a charge")
        }
        if assigned.reason == .monthly, expense.cycle == nil {
          let trip = budgets.live.contains { !$0.isMonthly && $0.currency == expense.currency && $0.covers(expense.occurredOn) }
          #expect(trip == false, "no trip in its currency held the date")
        }
      }
      let counted = Set(assignments.assignments.values.map(\.budget)).reduce(0) { $0 + assignments.expenses(assignedTo: $1).count }
      #expect(counted == assignments.assignments.count, "an expense is counted once at most")
    }
  }

  @Test func shouldStageEveryMonthlyLimitEditAsTheRulesSay() throws {
    try forAll(iterations: 300) { generator in
      var staging = BudgetStaging(base: Int64(generator.int(in: 0...10_000)), staged: nil)
      var day = Self.firstDay
      for _ in 0..<generator.int(in: 1...16) {
        day = day.adding(days: generator.int(in: 0...40)) ?? day
        let random = Int64(generator.int(in: 0...10_000))
        let current = staging.value(on: day)
        let limit = generator.pick(from: [current ?? random, staging.pending(on: day)?.amountMinor ?? random, random])
        guard limit != staging.latest(on: day) else { continue }
        let monthStart = try BudgetStaging.monthStart(of: day)
        let nextMonth = try BudgetStaging.nextMonthStart(of: day)
        let lastMonthEnd = try #require(monthStart.adding(days: -1))
        let opening = staging.value(on: lastMonthEnd)
        let restoresOpening = opening.map { limit <= $0 } ?? false
        let isRaise = !restoresOpening && (current.map { limit > $0 } ?? false)
        if isRaise, opening != current {
          #expect(throws: FinanceError.limitChangedThisMonth, "a raise after this month's limit changed") { try staging.monthlyLimit(to: limit, today: day) }
          continue
        }
        let next = try staging.monthlyLimit(to: limit, today: day)
        #expect(next.value(on: lastMonthEnd) == staging.value(on: lastMonthEnd), "last month keeps its limit")
        #expect(next.latest(on: day) == limit)
        #expect(next.value(on: nextMonth) == limit)
        let ceiling = max(opening ?? .min, current ?? .min)
        #expect(next.value(on: day) ?? .min <= ceiling, "no edit lifts this month above its opening limit or the limit in force before the edit")
        if isRaise {
          #expect(next.value(on: day) == current, "a raise waits for the next month")
          #expect(next.pending(on: day) == StagedAmount(amountMinor: limit, from: nextMonth))
        } else {
          #expect(next.value(on: monthStart) == limit, "a lowering, a return to the limit in force or a raise up to the opening limit holds for the whole month")
          #expect(next.pending(on: day) == nil)
        }
        staging = next
      }
    }
  }

  @Test func shouldNeverChangeTheLimitOfAnEndedMonthStillToClose() throws {
    try forAll(iterations: 300) { generator in
      var record = BudgetRecord(
        id: F.id(1), name: "Dollars", currency: F.usd, limitMinor: Int64(generator.int(in: 0...10_000)), period: .monthly, createdOn: Self.firstDay)
      var ended = [LocalDate: Int64?]()
      var closed = Set<LocalDate>()
      var day = Self.firstDay
      for _ in 0..<generator.int(in: 1...16) {
        day = day.adding(days: generator.int(in: 0...40)) ?? day
        var awaiting = [BudgetPeriod]()
        var month = Self.firstDay
        while let span = DateSpan.month(of: month), span.end < day {
          if ended[month] == nil { ended[month] = LiveBudget(record: record).limitMinor(on: span.end) }
          if !closed.contains(month) {
            if generator.chance(0.3) { closed.insert(month) } else { awaiting.append(BudgetPeriod(span: span)) }
          }
          month = try #require(month.adding(months: 1))
        }
        let budget = LiveBudget(record: record)
        var draft = BudgetDraft(budget, on: day)
        draft.limitMinor = Int64(generator.int(in: 0...10_000))
        let closes = BudgetCloseState(awaiting: [record.id: awaiting], closed: [], closedMonths: [])
        do throws(FinanceError) {
          if let preview = try BudgetEdits.preview(draft, of: budget, today: day, closes: closes) { record = preview.record }
        } catch {
          guard case .limitFixedUntilClosed(let start) = error else {
            #expect(error == .limitChangedThisMonth)
            continue
          }
          #expect(awaiting.contains { $0.start == start })
        }
        let edited = LiveBudget(record: record)
        for period in awaiting {
          #expect(edited.limitMinor(for: period) == ended[period.start] ?? nil, "an ended month still to close keeps the limit it ended with")
        }
      }
    }
  }

  @Test func shouldStageEveryOneOffEditAsTheRulesSay() throws {
    try forAll(iterations: 300) { generator in
      var staging = BudgetStaging(base: generator.chance(0.5) ? Int64(generator.int(in: 0...10_000)) : nil, staged: nil)
      var day = Self.firstDay
      for _ in 0..<generator.int(in: 1...12) {
        day = day.adding(days: generator.int(in: 0...40)) ?? day
        let threshold = generator.chance(0.2) ? nil : Int64(generator.int(in: 0...10_000))
        let next = try staging.oneOff(to: threshold, today: day)
        let current = staging.value(on: day)
        switch (threshold, current) {
        case (nil, _):
          #expect(next == BudgetStaging(base: nil, staged: nil))
        case (let threshold?, let current?) where threshold >= current:
          #expect(next == BudgetStaging(base: threshold, staged: nil), "a higher threshold applies at once")
        case (let threshold?, _):
          #expect(next.value(on: day) == current, "a lower threshold waits for the next month")
          #expect(next.value(on: try BudgetStaging.nextMonthStart(of: day)) == threshold)
        }
        staging = next
      }
    }
  }

  @Test func shouldAgreeOnEveryAssignmentWhenTwoDevicesCreateBudgetsThatCollide() async throws {
    let category = try AccrueStoreFixture.category("food")
    try await forAll(iterations: 12) { generator in
      let replicas = try await CausalReplicas(CausalReplicaSetup(count: 2, registry: AccrueSchema.registry, seed: generator.next()))
      _ = try await replicas.write(0) { transaction in
        try AccountSettingsRecord().create(in: &transaction)
        for (number, date, currency) in [(1, "2026-12-12", F.eur), (2, "2026-12-18", F.eur), (3, "2026-12-24", F.eur), (4, "2026-11-30", F.usd)] {
          try ExpenseRecord(id: FinanceFixture.expenseID(number), amountMinor: 1, currency: currency, occurredOn: F.date(date), category: category, loggedAtMillis: 1)
            .create(in: &transaction)
        }
      }
      try await replicas.settle()
      let drafts = [
        [F.trip("Lisbon", F.eur, limitMinor: 1, from: "2026-12-10", through: "2026-12-20"), F.monthly("Dollars", F.usd, limitMinor: 1)],
        [F.trip("Porto", F.eur, limitMinor: 1, from: "2026-12-15", through: "2026-12-25"), F.monthly("Also dollars", F.usd, limitMinor: 1)],
      ]
      for index in 0..<2 {
        await replicas.advanceClock(of: index, by: .milliseconds(Int64(generator.int(in: 0...5))))
        let created = F.date(index == 0 ? "2026-11-20" : "2026-11-21")
        _ = try await replicas.write(index) { transaction in
          for (offset, draft) in drafts[index].enumerated() { try BudgetEdits.create(draft, id: F.id(index * 10 + offset), today: created, in: &transaction) }
        }
      }
      while try await replicas.step(using: &generator) {}
      try await replicas.settle()
      let first = try await replicas.store(0).read { transaction in try BudgetAssignments.load(from: transaction) }
      let second = try await replicas.store(1).read { transaction in try BudgetAssignments.load(from: transaction) }
      #expect(first == second)
      #expect(first.budgets.live.count == 4)
      #expect(first.assignments[FinanceFixture.expenseID(1)]?.budget == F.id(0))
      #expect(first.assignments[FinanceFixture.expenseID(2)]?.budget == F.id(0), "the trip created first takes the days both hold")
      #expect(first.assignments[FinanceFixture.expenseID(3)]?.budget == F.id(10))
      #expect(first.assignments[FinanceFixture.expenseID(4)]?.budget == F.id(1), "the monthly budget created first takes the currency")
    }
  }
}
