import Foundation
import ShadowCore
import ShadowStore
import Testing

@testable import AccrueCore

@Suite("Money records", TestTimeLimit.quick)
struct MoneyRecordTests {
  private static let id = AccrueStoreFixture.uuid("0190f3a0-0000-7000-8000-0000000000d1")
  private static let budget = AccrueStoreFixture.uuid("0190f3a0-0000-7000-8000-0000000000d2")
  private static let goal = AccrueStoreFixture.uuid("0190f3a0-0000-7000-8000-0000000000d3")
  private static let change = AccrueStoreFixture.uuid("0190f3a0-0000-7000-8000-0000000000d4")

  private func roundTrip<Record: AccrueRecord>(_ record: Record, in store: VaultStore) async throws {
    _ = try await store.write { transaction in try record.create(in: &transaction) }
    let read = try await store.read { transaction in try Record.read(record.ref, in: transaction) }
    #expect(read == .readable(AccrueEntry(record: record, isRemoved: false)), "\(Record.kind.rawValue) did not round-trip")
  }

  private func rank(_ text: String) throws -> ListRank {
    guard let rank = ListRank(text) else { throw AccrueFixtureError(description: "\(text) is not a rank") }
    return rank
  }

  @Test func shouldRoundTripTheBudgetCloseAndGoalRecords() async throws {
    let store = try AccrueStore.openInMemory()
    let eur = try AccrueStoreFixture.currency("EUR")
    let jpy = try AccrueStoreFixture.currency("JPY")
    let day = try AccrueStoreFixture.date("2026-11-20")
    let december = try AccrueStoreFixture.date("2026-12-01")
    try await roundTrip(
      BudgetRecord(
        id: BudgetRecord.homeID, name: "Home", currency: eur, limitMinor: 150_000, period: .monthly, stagedLimit: StagedAmount(amountMinor: 180_000, from: december),
        oneOffFromMinor: 40_000, stagedOneOff: StagedAmount(amountMinor: 30_000, from: december), createdOn: day), in: store)
    try await roundTrip(
      BudgetRecord(
        id: Self.budget, name: "Kyoto", currency: jpy, limitMinor: 9_000_000, period: .trip(from: day, through: try AccrueStoreFixture.date("2026-11-30")), createdOn: day),
      in: store)
    try await roundTrip(BudgetRecord(id: Self.id, currency: eur, period: .monthly, createdOn: day), in: store)
    try await roundTrip(
      PeriodCloseRecord(
        budget: Self.budget, periodStart: december,
        close: PeriodClose(
          depositedMinor: 1_250, currency: eur, rate: try AccrueStoreFixture.decimal("0.0061"), closedOn: day, spentMinor: 8_000_000, limitMinor: 9_000_000,
          medianExpenseMinor: 450_000)), in: store)
    try await roundTrip(
      PeriodCloseRecord(
        budget: BudgetRecord.homeID, periodStart: december,
        close: PeriodClose(depositedMinor: 0, currency: eur, closedOn: day, spentMinor: 210_000, limitMinor: nil, medianExpenseMinor: nil)), in: store)
    try await roundTrip(
      SavingsGoalRecord(
        id: Self.goal, name: "New bike", symbol: "bicycle", targetMinor: 120_000, currency: eur, targetDate: try AccrueStoreFixture.date("2027-06-01"),
        rank: try rank("V"), createdOn: day, state: .known(.bought)), in: store)
    try await roundTrip(
      SavingsGoalRecord(id: Self.id, name: "Rainy day", symbol: "umbrella", targetMinor: 50_000, currency: eur, rank: try rank("a1"), createdOn: day, state: .unknown("paused")),
      in: store)
  }

  @Test func shouldRoundTripTheOptionalFieldsOfEachKind() async throws {
    let store = try AccrueStore.openInMemory()
    let eur = try AccrueStoreFixture.currency("EUR")
    let day = try AccrueStoreFixture.date("2026-11-20")
    let groceries = try AccrueStoreFixture.category("groceries")
    try await roundTrip(
      ExpenseRecord(
        id: Self.id, amountMinor: 999, currency: eur, occurredOn: day, category: groceries, budget: Self.budget, fromSavingsMinor: 400, goal: Self.goal,
        cycle: ExpenseCycleSeed(subscription: Self.id, amountMinor: 999, occurredOn: day, category: groceries), loggedAtMillis: 5), in: store)
    try await roundTrip(
      SubscriptionRecord(
        id: Self.id, name: "Music", amountMinor: 999, currency: eur, frequency: .known(.monthly), billingDay: 3, anchorOn: day, category: groceries, budget: Self.budget),
      in: store)
    try await roundTrip(ExpenseCategoryRecord(key: groceries, label: "Groceries", essential: false), in: store)
    try await roundTrip(
      AccountSettingsRecord(
        defaultCurrency: eur, enabledCurrencies: [eur], monthlyBudget: MoneyAmount(amountMinor: 150_000, currency: eur), timeZone: "Europe/Oslo"), in: store)
    let change = ExpenseChangeRecord(
      id: Self.change, expense: Self.id, atMillis: 7,
      changes: [.amount(from: 999, to: 0), .budget(from: nil, to: Self.budget), .fromSavings(from: 400, to: nil), .goal(from: Self.goal, to: nil)],
      reason: .known(.refund))
    _ = try await store.write { transaction in try change.append(in: &transaction) }
    #expect(try await store.read { transaction in try ExpenseChangeRecord.read(id: change.id, in: transaction) }.entry?.record == change)
  }

  @Test func shouldListTheExpenseFieldsAnEditMoved() throws {
    let day = try AccrueStoreFixture.date("2026-11-20")
    let before = ExpenseRecord(
      id: Self.id, amountMinor: 999, currency: try AccrueStoreFixture.currency("EUR"), occurredOn: day, category: try AccrueStoreFixture.category("groceries"),
      budget: Self.budget, loggedAtMillis: 5)
    var after = before
    after.budget = nil
    after.fromSavingsMinor = 300
    after.goal = Self.goal
    #expect(ExpenseFieldChange.changes(from: before, to: after) == [.budget(from: Self.budget, to: nil), .fromSavings(from: nil, to: 300), .goal(from: nil, to: Self.goal)])
    var cycled = before
    cycled.cycle = ExpenseCycleSeed(subscription: Self.id, amountMinor: 1, occurredOn: day, category: before.category)
    #expect(ExpenseFieldChange.changes(from: before, to: cycled).isEmpty, "the cycle seed is not the owner's edit")
    let seed = try #require(cycled.cycle)
    #expect(ExpenseCycleSeed(stored: seed.stored) == seed)
    #expect(seed.stored.objectValue?["subscription"] == .string(Self.id.lowercasedString))
    #expect(ExpenseCycleSeed(stored: ["amount_minor": 1, "occurred_on": "2026-11-20", "category": "groceries"]) == nil, "a seed names its subscription")
    for change in ExpenseFieldChange.changes(from: before, to: after) { #expect(ExpenseFieldChange(stored: change.stored) == change) }
    #expect(ExpenseFieldChange(stored: ["field": "budget", "from": "not-a-uuid"]) == nil)
  }

  @Test func shouldReadRecordsWrittenWithoutTheirOptionalFields() async throws {
    let store = try AccrueStore.openInMemory()
    let expense = ExpenseRecord.ref(Self.id)
    let subscription = SubscriptionRecord.ref(Self.id)
    let groceries = try AccrueStoreFixture.category("groceries")
    let change = ExpenseChangeRecord.ref(Self.change)
    _ = try await store.write { transaction in
      try transaction.set(
        expense, ["amount_minor": 999, "currency": "EUR", "occurred_on": "2026-11-20", "category": "groceries", "logged_at_millis": 5, "removed": false])
      try transaction.set(
        subscription,
        [
          "name": "Music", "amount_minor": 999, "currency": "EUR", "frequency": "monthly", "billing_day": 3, "anchor_on": "2026-11-20", "category": "groceries",
          "reminder_enabled": false, "reminder_lead": "on_day", "active": true, "removed": false,
        ])
      try transaction.set(AccrueKey.expenseCategory(groceries).ref, ["natural_key": AccrueKey.expenseCategory(groceries).stored, "label": "Groceries", "archived": false])
      try transaction.set(
        AccrueKey.accountSettings.ref,
        ["natural_key": AccrueKey.accountSettings.stored, "default_currency": "EUR", "enabled_currencies": ["EUR"]])
      try transaction.append(change, item: ["expense": .string(Self.id.lowercasedString), "at_millis": 7, "changes": [["field": "amount_minor", "from": 999, "to": 500]]])
    }
    let expenseRead = try await store.read { transaction in try ExpenseRecord.read(expense, in: transaction) }.entry?.record
    #expect(expenseRead?.budget == nil && expenseRead?.fromSavingsMinor == nil && expenseRead?.goal == nil && expenseRead?.cycle == nil)
    #expect(expenseRead?.amountMinor == 999)
    #expect(try await store.read { transaction in try SubscriptionRecord.read(subscription, in: transaction) }.entry.map { $0.record.budget == nil } == true)
    let category = try await store.read { transaction in try ExpenseCategoryRecord.read(key: .expenseCategory(groceries), in: transaction) }.entry?.record
    #expect(category.map { $0.essential == nil } == true)
    let settings = try #require(try await store.read { transaction in try AccountSettingsRecord.read(key: .accountSettings, in: transaction) }.entry?.record)
    #expect(settings.monthlyBudget == nil && settings.timeZone == nil)
    #expect(AccountZone(settings: settings) == .unset)
    let changeRead = try await store.read { transaction in try ExpenseChangeRecord.read(id: Self.change, in: transaction) }.entry?.record
    #expect(changeRead == ExpenseChangeRecord(id: Self.change, expense: Self.id, atMillis: 7, changes: [.amount(from: 999, to: 500)]))
  }

  @Test func shouldKeepTheFirstCloseEitherDeviceRecordedWhole() async throws {
    let clock = AccrueTestClock()
    let first = try AccrueStore.openInMemory(wallClock: clock.function)
    let second = try AccrueStore.openInMemory(wallClock: clock.function)
    let eur = try AccrueStoreFixture.currency("EUR")
    let periodStart = try AccrueStoreFixture.date("2026-11-01")
    let closedOn = try AccrueStoreFixture.date("2026-12-04")
    let earlier = PeriodClose(depositedMinor: 1_000, currency: eur, closedOn: closedOn, spentMinor: 40_000, limitMinor: 50_000, medianExpenseMinor: 2_500)
    let later = PeriodClose(
      depositedMinor: 2_000, currency: eur, rate: try AccrueStoreFixture.decimal("0.0061"), closedOn: closedOn, spentMinor: 30_000, limitMinor: 60_000, medianExpenseMinor: 1_500)
    _ = try await second.write { transaction in try PeriodCloseRecord(budget: Self.budget, periodStart: periodStart, close: earlier).create(in: &transaction) }
    clock.advance()
    _ = try await first.write { transaction in try PeriodCloseRecord(budget: Self.budget, periodStart: periodStart, close: later).create(in: &transaction) }
    try await AccrueStoreFixture.exchange(first, second)
    for store in [first, second] {
      let read = try await store.read { transaction in try PeriodCloseRecord.read(key: .periodClose(budget: Self.budget, periodStart: periodStart), in: transaction) }
      #expect(read.entry?.record.close == earlier, "the later close's rate must not fill the first close")
    }
    #expect(AccrueSchema.isRemovable(.periodClose) == false)
  }

  @Test func shouldKeepAnotherDevicesHomeLimitThroughALaterWriteThatOnlyEnsuresHome() async throws {
    let clock = AccrueTestClock()
    let first = try AccrueStore.openInMemory(wallClock: clock.function)
    let lagging = try AccrueStore.openInMemory(wallClock: clock.function)
    let eur = try AccrueStoreFixture.currency("EUR")
    let created = try AccrueStoreFixture.date("2026-11-20")
    let home = BudgetRecord(id: BudgetRecord.homeID, name: "Home", currency: eur, limitMinor: 150_000, period: .monthly, createdOn: created)
    _ = try await first.write { transaction in try home.create(in: &transaction) }
    clock.advance()
    _ = try await first.write { transaction in try BudgetRecord.edit(id: BudgetRecord.homeID, in: &transaction) { $0.limitMinor = 100_000 } }
    clock.advance()
    let ensured = BudgetRecord(id: BudgetRecord.homeID, currency: eur, period: .monthly, createdOn: try AccrueStoreFixture.date("2026-11-25"))
    let written = try await lagging.write { transaction in try ensured.create(in: &transaction) }
    #expect(written.first.map { Set($0.fields.keys) } == ["currency", "period", "created_on", "removed"])
    try await AccrueStoreFixture.exchange(first, lagging)
    var expected = home
    expected.limitMinor = 100_000
    for store in [first, lagging] {
      #expect(try await store.read { transaction in try BudgetRecord.read(id: BudgetRecord.homeID, in: transaction) } == .readable(AccrueEntry(record: expected, isRemoved: false)))
    }
  }

  @Test func shouldRefuseMovingABudgetsOrGoalsFirstWriterFields() async throws {
    let store = try AccrueStore.openInMemory()
    let eur = try AccrueStoreFixture.currency("EUR")
    let usd = try AccrueStoreFixture.currency("USD")
    let day = try AccrueStoreFixture.date("2026-11-20")
    let budget = BudgetRecord(id: Self.budget, name: "Home", currency: eur, limitMinor: 100, period: .monthly, createdOn: day)
    let goal = SavingsGoalRecord(id: Self.goal, name: "Bike", symbol: "bicycle", targetMinor: 100, currency: eur, rank: try rank("V"), createdOn: day)
    _ = try await store.write { transaction in
      try budget.create(in: &transaction)
      try goal.create(in: &transaction)
    }
    let attempts: [(String, @Sendable (inout WriteTransaction) throws(AccrueRecordError) -> Void)] = [
      ("currency", { transaction throws(AccrueRecordError) in try BudgetRecord.edit(id: Self.budget, in: &transaction) { $0.currency = usd } }),
      ("created_on", { transaction throws(AccrueRecordError) in try BudgetRecord.edit(id: Self.budget, in: &transaction) { $0.createdOn = day.adding(days: 1) ?? day } }),
      ("currency", { transaction throws(AccrueRecordError) in try SavingsGoalRecord.edit(id: Self.goal, in: &transaction) { $0.currency = usd } }),
      ("created_on", { transaction throws(AccrueRecordError) in try SavingsGoalRecord.edit(id: Self.goal, in: &transaction) { $0.createdOn = day.adding(days: 1) ?? day } }),
    ]
    for (field, attempt) in attempts {
      let refused = try await store.write { transaction -> String? in
        do throws(AccrueRecordError) {
          try attempt(&transaction)
          return nil
        } catch {
          guard case .firstWriterField(_, let refused) = error else { return "unexpected \(error)" }
          return refused
        }
      }
      #expect(refused == field)
    }
    let changes = try await store.write { transaction in
      try BudgetRecord.edit(id: Self.budget, in: &transaction) { budget in
        budget.limitMinor = 90
        budget.period = .trip(from: day, through: day)
      }
    }
    #expect(changes.first.map { Set($0.fields.keys) } == ["limit_minor", "period"])
  }

  @Test func shouldRefuseABudgetPeriodThatIsNotAValidSpan() throws {
    let from = try AccrueStoreFixture.date("2026-11-20")
    let through = try AccrueStoreFixture.date("2026-11-25")
    #expect(BudgetPeriodKind(stored: BudgetPeriodKind.trip(from: from, through: through).stored) == .trip(from: from, through: through))
    #expect(BudgetPeriodKind(stored: BudgetPeriodKind.trip(from: from, through: from).stored) == .trip(from: from, through: from))
    #expect(BudgetPeriodKind(stored: BudgetPeriodKind.monthly.stored) == .monthly)
    #expect(BudgetPeriodKind.monthly.stored == ["kind": "monthly"])
    let refused: [JSONValue] = [
      ["kind": "trip", "from": "2026-11-25", "through": "2026-11-20"], ["kind": "trip", "from": "2026-11-25"], ["kind": "monthly", "from": "2026-11-25"],
      ["kind": "weekly"], ["kind": "monthly", "extra": 1], "monthly", ["kind": "trip", "from": "2026-11-20", "through": "25 November"],
    ]
    for json in refused { #expect(BudgetPeriodKind(stored: json) == nil, "\(json)") }
  }

  @Test func shouldReadABudgetWithAMalformedPeriodAsUnreadable() async throws {
    let store = try AccrueStore.openInMemory()
    let ref = BudgetRecord.ref(Self.budget)
    _ = try await store.write { transaction in
      try transaction.set(
        ref,
        [
          "name": "Trip", "currency": "EUR", "limit_minor": 100, "created_on": "2026-11-20", "removed": false,
          "period": ["kind": "trip", "from": "2026-11-25", "through": "2026-11-20"],
        ])
    }
    #expect(try await store.read { transaction in try BudgetRecord.read(ref, in: transaction) } == .unreadable(.invalid(field: "period")))
  }

  @Test func shouldOrderListRanksByTheirBytesAndRefuseRanksWithoutRoomBelow() throws {
    #expect(try rank("0V") < (try rank("1")))
    #expect(try rank("Z") < (try rank("a")))
    #expect(try rank("a") < (try rank("a1")))
    #expect(try rank("9") < (try rank("A")))
    for text in ["", "0", "a0", "a-b", "é", String(repeating: "a", count: ListRank.maximumLength + 1)] { #expect(ListRank(text) == nil, "\(text)") }
    #expect(ListRank(String(repeating: "a", count: ListRank.maximumLength)) != nil)
  }

  @Test func shouldPinTheHomeBudgetIDSoEveryDeviceCreatesTheSameHome() throws {
    #expect(BudgetRecord.homeID == derivedID("com.shadow.library.accruecore.home-budget", "home"))
    #expect(BudgetRecord.homeID.lowercasedString == "084bdce5-5470-8e92-a4c8-38efebcd7a45")
    let eur = try AccrueStoreFixture.currency("EUR")
    let day = try AccrueStoreFixture.date("2026-11-20")
    #expect(BudgetRecord(id: BudgetRecord.homeID, currency: eur, period: .monthly, createdOn: day).isHome)
    #expect(!BudgetRecord(id: Self.budget, currency: eur, period: .monthly, createdOn: day).isHome)
  }
}
