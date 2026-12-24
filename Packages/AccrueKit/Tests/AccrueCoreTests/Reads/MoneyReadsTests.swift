import Foundation
import GRDB
import ShadowCore
import ShadowStore
import Testing

@testable import AccrueCore

@Suite("Money reads", TestTimeLimit.standard)
struct MoneyReadsTests {
  private static let today = MoneyReadsFixture.date("2026-11-21")

  /// Monthly budgets in EUR and USD; this week: 12.00 EUR food, 50.00 USD, and 1,000 JPY and 1.500 KWD no budget counts; earlier this month 8.00 EUR groceries.
  private static func seeded() async throws -> VaultStore {
    let store = try AccrueStore.openInMemory()
    try await MoneyReadsFixture.seed(
      store,
      [
        AccountSettingsRecord(), MoneyReadsFixture.main(limitMinor: 20_000), MoneyReadsFixture.monthly("USD"),
        MoneyReadsFixture.expense(1, 1200, "EUR", on: "2026-11-20", merchant: "Café Rot", note: "Lunch"),
        MoneyReadsFixture.expense(2, 5000, "USD", on: "2026-11-19", category: "shopping", merchant: "Books"),
        MoneyReadsFixture.expense(3, 1000, "JPY", on: "2026-11-19", category: "transport"),
        MoneyReadsFixture.expense(4, 1500, "KWD", on: "2026-11-17", category: "transport"),
        MoneyReadsFixture.expense(5, 800, "EUR", on: "2026-11-02", category: "groceries"),
        MoneyReadsFixture.expense(6, 400, "EUR", on: "2026-10-15", category: "food"),
      ])
    return store
  }

  private static func current(_ range: FinanceRange, in store: VaultStore) async throws -> MoneyPeriod {
    try await MoneyReads.period(in: store, range: range, anchor: nil, today: today)
  }

  @Test func shouldTotalEachCurrencyApartBudgetedOnesFirstAndStandOnlyOnTheBudgetsOwn() async throws {
    let store = try await Self.seeded()
    let overview = try await MoneyReads.overview(in: store, today: Self.today)
    #expect(overview.usualCurrency == MoneyReadsFixture.currency("EUR"))
    let week = try await Self.current(.week, in: store).spend
    #expect(week.currencies.map(\.currency.code) == ["EUR", "USD", "JPY", "KWD"], "the budgets' currencies in their order, then the others by code")
    #expect(week.currencies.map(\.totalMinor) == [1200, 5000, 1000, 1500], "each in its own minor units")

    let month = try await Self.current(.month, in: store)
    let euros = try #require(month.spend.spend(in: MoneyReadsFixture.currency("EUR")))
    #expect(euros.totalMinor == 2000 && euros.count == 2)
    #expect(euros.daysLogged == 2 && euros.averagePerDayMinor == 1000)
    #expect(month.spend.comparison == DateSpan(start: MoneyReadsFixture.date("2026-10-01"), end: MoneyReadsFixture.date("2026-10-21")))
    #expect(euros.previousMinor == 400 && euros.delta == Fraction.exactly(2000 - 400, 400))
    #expect(month.spend.spend(in: MoneyReadsFixture.currency("USD"))?.delta == nil, "no dollars the month before")

    guard case .current(let standings) = month.budgets else { throw AccrueFixtureError(description: "the month holding today shows the standings") }
    #expect(standings.budgets.map(\.spend.spentMinor) == [2000, 5000], "yen and dinars no budget counts are in none")
    #expect(standings.main?.leftMinor == 18_000)
    #expect(standings.main?.phase.daysLeft == 10)
  }

  @Test func shouldBreakEachCurrencyDownByCategoryLargestFirst() async throws {
    let store = try await Self.seeded()
    let month = try await Self.current(.month, in: store).spend
    let slices = try #require(month.spend(in: MoneyReadsFixture.currency("EUR"))).categories
    #expect(slices.map(\.category.key) == ["food", "groceries"])
    for (code, minor) in [("JPY", Int64(1000)), ("KWD", 1500)] {
      let transport = try #require(month.spend(in: MoneyReadsFixture.currency(code))).categories
      #expect(transport.map(\.category.key) == ["transport"] && transport.map(\.totalMinor) == [minor])
    }
  }

  @Test func shouldListExpensesNewestFirstFilteredSearchedAndPaged() async throws {
    let store = try await Self.seeded()
    let month = DateSpan.month(of: Self.today)
    let all = try await MoneyReads.expenses(in: store, matching: ExpenseQuery(filter: ExpenseFilter(dates: try #require(month.map(ExpenseDates.span)))))
    #expect(all.rows.items.map(\.expense.id) == [1, 3, 2, 4, 5].map(MoneyReadsFixture.id), "by date, then logged time, then id, all descending")
    #expect(all.rows.items.map(\.budget) == [MoneyReadsFixture.mainID, nil, BudgetRecord.monthlyID(for: MoneyReadsFixture.currency("USD")), nil, MoneyReadsFixture.mainID])
    let searched = try await MoneyReads.expenses(in: store, matching: ExpenseQuery(search: "  café "))
    #expect(searched.rows.items.map(\.expense.id) == [MoneyReadsFixture.id(1)], "the note and merchant are matched, case-insensitively")
    let byCategory = try await MoneyReads.expenses(in: store, matching: ExpenseQuery(filter: ExpenseFilter(categories: [MoneyReadsFixture.category("transport")])))
    #expect(byCategory.rows.total == 2)
    let page = try await MoneyReads.expenses(in: store, matching: ExpenseQuery(page: try PageRequest(offset: 4, limit: 4)))
    #expect(page.rows.total == 6)
    #expect(page.rows.items.map(\.expense.id) == [MoneyReadsFixture.id(5), MoneyReadsFixture.id(6)])
    #expect(!page.rows.hasMore)
    #expect(throws: AccrueReadError.self) { try PageRequest(offset: -1, limit: 4) }
    #expect(throws: AccrueReadError.self) { try PageRequest(offset: 0, limit: 0) }
  }

  @Test func shouldReadAVaultWithoutBudgets() async throws {
    let store = try AccrueStore.openInMemory()
    try await MoneyReadsFixture.seed(store, [MoneyReadsFixture.expense(1, 100, "USD", on: "2026-11-20")])
    #expect(try await MoneyReads.subscriptions(in: store, today: Self.today).items.isEmpty)
    let listing = try await MoneyReads.expenses(in: store, matching: ExpenseQuery())
    #expect(listing.rows.items.map(\.budget) == [nil])
    #expect(listing.summary.currencies.map(\.totalMinor) == [100])
    #expect(try await MoneyReads.overview(in: store, today: Self.today).usualCurrency == nil)
    #expect(try await MoneyReads.budgetStandings(in: store, today: Self.today).budgets.isEmpty)
    #expect(try await MoneyReads.trend(of: nil, in: store, today: Self.today) == nil)
  }

  @Test func shouldListSubscriptionsWithDueStatesTotalsUpcomingAndCollisions() async throws {
    let store = try AccrueStore.openInMemory()
    let gym = SubscriptionRecord(
      id: MoneyReadsFixture.id(10), name: "Gym", amountMinor: 3000, currency: MoneyReadsFixture.currency("EUR"), frequency: .known(.monthly), billingDay: 25,
      anchorOn: MoneyReadsFixture.date("2026-11-25"), category: MoneyReadsFixture.category("health"), reminderEnabled: true, reminderLead: .known(.threeDays))
    let music = SubscriptionRecord(
      id: MoneyReadsFixture.id(11), name: "Music", amountMinor: 12_000, currency: MoneyReadsFixture.currency("USD"), frequency: .known(.yearly), billingDay: 25,
      anchorOn: MoneyReadsFixture.date("2026-11-25"), category: MoneyReadsFixture.category("subs"))
    let paper = SubscriptionRecord(
      id: MoneyReadsFixture.id(12), name: "Paper", amountMinor: 1000, currency: MoneyReadsFixture.currency("JPY"), frequency: .known(.weekly), billingDay: 1,
      anchorOn: MoneyReadsFixture.date("2026-11-18"), category: MoneyReadsFixture.category("subs"))
    let paused = SubscriptionRecord(
      id: MoneyReadsFixture.id(13), name: "Paused", amountMinor: 500, currency: MoneyReadsFixture.currency("EUR"), frequency: .known(.monthly), billingDay: 1,
      anchorOn: MoneyReadsFixture.date("2026-11-01"), category: MoneyReadsFixture.category("subs"), active: false)
    try await MoneyReadsFixture.seed(
      store,
      [
        AccountSettingsRecord(), MoneyReadsFixture.main(), MoneyReadsFixture.monthly("USD"), MoneyReadsFixture.monthly("JPY", createdOn: "2026-01-03"), gym, music, paper, paused,
      ])
    var overview = try await MoneyReads.subscriptions(in: store, today: Self.today)
    #expect(overview.items.map(\.subscription.name) == ["Paused", "Paper", "Gym", "Music"])
    let byName = Dictionary(uniqueKeysWithValues: overview.items.map { ($0.subscription.name, $0) })
    #expect(byName["Gym"]?.dueState == SubscriptionDueState.none, "four days out, past a three-day reminder lead")
    #expect(byName["Gym"]?.reminderOn == MoneyReadsFixture.date("2026-11-22"))
    #expect(byName["Music"]?.dueState == .upcoming, "no reminder: the seven-day default window")
    #expect(byName["Paper"]?.dueState == .overdue)
    #expect(byName["Paused"]?.dueState == SubscriptionDueState.none)
    #expect(overview.totals.map(\.currency.code) == ["EUR", "USD", "JPY"])
    #expect(overview.totals.map(\.activeCount) == [1, 1, 1], "the paused one costs nothing")
    #expect(overview.totals.map(\.monthlyMinor) == [3000, 1000, 4333])
    #expect(overview.totals.map(\.yearlyMinor) == [36_000, 12_000, 51_996])
    #expect(byName["Paper"]?.monthlyEquivalent.amountMinor == 4333, "weekly: ×52/12, truncated as the reference's BigInt")
    #expect(
      overview.totals.map(\.highlight) == [
        .next(subscription: gym.id, dueOn: MoneyReadsFixture.date("2026-11-25")), .next(subscription: music.id, dueOn: MoneyReadsFixture.date("2026-11-25")),
        .overdue(subscription: paper.id, dueOn: MoneyReadsFixture.date("2026-11-18"), count: 1),
      ], "each currency has its own")
    #expect(overview.upcoming.map(\.subscription) == [gym.id, music.id, paper.id, paper.id, paper.id, paper.id], "every cycle in the window, none already overdue")
    #expect(overview.upcoming.map(\.dueOn.isoString) == ["2026-11-25", "2026-11-25", "2026-11-25", "2026-12-02", "2026-12-09", "2026-12-16"])
    let collision = try #require(overview.collisions.first)
    #expect(collision.date == MoneyReadsFixture.date("2026-11-25"))
    #expect(collision.totals.map(\.amountMinor) == [3000, 12_000, 1000], "never added up across currencies")

    try await MoneyReadsFixture.write(store) { transaction in
      _ = try SubscriptionCycles.confirm(
        CycleConfirmation(subscription: paper.id, billingDate: MoneyReadsFixture.date("2026-11-18")), loggedAtMillis: MoneyReadsFixture.millis(Self.today), in: &transaction)
    }
    overview = try await MoneyReads.subscriptions(in: store, today: Self.today)
    let confirmed = try #require(overview.items.first { $0.subscription.id == paper.id })
    #expect(confirmed.lastConfirmed == MoneyReadsFixture.date("2026-11-18"))
    #expect(confirmed.nextDue == MoneyReadsFixture.date("2026-11-25"))
    #expect(overview.totals.last?.highlight == .next(subscription: paper.id, dueOn: MoneyReadsFixture.date("2026-11-25")))
    #expect(overview.collisions.first?.totals.map(\.currency.code) == ["EUR", "USD", "JPY"])

    let charges = try await MoneyReads.expenses(in: store, matching: ExpenseQuery(search: "PAPER"))
    #expect(charges.rows.items.map(\.chargeName) == ["Paper"], "a charge is found and named by its subscription")
    try await MoneyReadsFixture.write(store) { transaction in try SubscriptionEdits.delete(paper.id, in: &transaction) }
    #expect(try await MoneyReads.expenses(in: store, matching: ExpenseQuery()).rows.items.map(\.chargeName) == ["Paper"], "also once the subscription is deleted")
  }

  @Test func shouldListCategoriesWithTheirArchivedState() async throws {
    let store = try await Self.seeded()
    try await MoneyReadsFixture.seed(
      store,
      [
        ExpenseCategoryRecord(key: MoneyReadsFixture.category("home"), label: "Home", archived: true),
        ExpenseCategoryRecord(key: MoneyReadsFixture.category("pets"), label: "Pets"),
      ])
    let overview = try await MoneyReads.categories(in: store, today: Self.today)
    #expect(overview.categories.map(\.key.key) == ["food", "groceries", "transport", "bills", "health", "shopping", "home", "subs", "uncat", "pets"])
    #expect(overview.categories.first { $0.key.key == "home" }?.isArchived == true)
    #expect(overview.categories.first { $0.key.key == "uncat" }?.isPermanent == true)
    #expect(overview.categories.first { $0.key.key == "pets" }?.isBuiltIn == false)
    #expect(overview.thisMonth.map(\.currency.code) == ["EUR", "USD", "JPY", "KWD"])
    #expect(overview.thisMonth.first?.categories.count == 10, "every category, spent on or not")
  }

  private static func refusal(_ body: @escaping @Sendable (inout WriteTransaction) throws -> Void, in store: VaultStore) async -> FinanceError? {
    do {
      try await store.write { transaction in try body(&transaction) }
      return nil
    } catch {
      guard case .aborted(let inner as FinanceError) = error else { return nil }
      return inner
    }
  }

  private static func changeRecords(_ store: VaultStore) async throws -> Int {
    try await store.read { transaction in try ExpenseChangeRecord.listing(in: transaction).entries.count }
  }

  private static func moment(hour: Int, on day: String = "2026-11-21") -> EditMoment {
    MoneyReadsFixture.moment(on: MoneyReadsFixture.date(day), hour: hour)
  }

  private static func budgeted() async throws -> VaultStore {
    let store = try AccrueStore.openInMemory()
    try await MoneyReadsFixture.seed(store, [MoneyReadsFixture.main()])
    return store
  }

  @Test func shouldReadAnExpensesHistoryAsTypedDiffsFromItsChanges() async throws {
    let store = try await Self.budgeted()
    let id = MoneyReadsFixture.id(1)
    let created = MoneyReadsFixture.expense(1, 1250, "EUR", on: "2026-11-20", merchant: "Café")
    try await MoneyReadsFixture.write(store) { transaction in try ExpenseEdits.create(created, today: Self.moment(hour: 9, on: "2026-11-20").today, in: &transaction) }

    let currency = await Self.refusal(
      { transaction in
        try ExpenseEdits.update(id, at: Self.moment(hour: 8), in: &transaction) { expense in
          expense.amountMinor = 99
          expense.currency = MoneyReadsFixture.currency("USD")
        }
      }, in: store)
    guard case .expenseFieldFixed("currency")? = currency else {
      Issue.record("moving the currency is FIN_006, not \(String(describing: currency))")
      return
    }
    let logged = await Self.refusal(
      { transaction in
        try ExpenseEdits.update(id, at: Self.moment(hour: 8), in: &transaction) { $0.loggedAtMillis += 1 }
      }, in: store)
    guard case .expenseFieldFixed("logged_at_millis")? = logged else {
      Issue.record("the logging time is fixed, not \(String(describing: logged))")
      return
    }

    let edit = try await store.write { transaction in
      try ExpenseEdits.update(id, at: Self.moment(hour: 9), in: &transaction) { expense in
        expense.amountMinor = 1500
        expense.merchant = nil
      }
    }
    #expect(edit != nil)
    let unchanged = try await store.write { transaction in try ExpenseEdits.update(id, at: Self.moment(hour: 10), in: &transaction) { $0.note = "" } }
    #expect(unchanged == nil, "an edit that moves nothing the owner sees writes nothing")
    try await MoneyReadsFixture.write(store) { transaction in
      _ = try transaction.append(ExpenseChangeRecord.ref(AccrueStoreFixture.uniqueID(77)), item: ["expense": id.stored, "split": .string("newer")])
    }
    var history = try await MoneyReads.history(of: id, in: store)
    #expect(history.expense.entry?.record.amountMinor == 1500)
    #expect(history.expense.entry?.record.currency == MoneyReadsFixture.currency("EUR"))
    #expect(
      history.entries.map(\.action) == [
        .updated(changes: [.amount(from: 1250, to: 1500), .merchant(from: "Café", to: nil)]), .created,
      ])
    #expect(history.entries.map(\.instantMillis) == [Self.moment(hour: 9).instantMillis, created.loggedAtMillis])
    #expect(history.unreadableChanges == 1, "a newer device's change is counted, not dropped")
    #expect(try await Self.changeRecords(store) == 1)

    try await MoneyReadsFixture.write(store) { transaction in try ExpenseEdits.delete(id, in: &transaction) }
    #expect(try await Self.changeRecords(store) == 0, "the deletion purges the change records holding the old merchant")
    let purged = try await store.read { transaction in
      try transaction.states(ofKind: AccrueKind.expenseChange.entityKind, scope: .vault).allSatisfy { if case .purged = $0.state { true } else { false } }
    }
    #expect(purged)
    history = try await MoneyReads.history(of: id, in: store)
    #expect(history.expense.entry?.isRemoved == true)
    #expect(history.entries.isEmpty, "a deleted expense keeps no history")
    let afterDelete = await Self.refusal(
      { transaction in
        try ExpenseEdits.update(id, at: Self.moment(hour: 13), in: &transaction) { $0.amountMinor = 1 }
      }, in: store)
    guard case .expenseAbsent(id)? = afterDelete else {
      Issue.record("a deleted expense is absent to an edit, not \(String(describing: afterDelete))")
      return
    }

    let otherCurrency = await Self.refusal(
      { transaction in
        try ExpenseEdits.create(MoneyReadsFixture.expense(1, 700, "USD", on: "2026-11-21"), today: Self.moment(hour: 14).today, in: &transaction)
      }, in: store)
    guard case .expenseFieldFixed("currency")? = otherCurrency else {
      Issue.record("an id keeps its first currency, not \(String(describing: otherCurrency))")
      return
    }
    try await MoneyReadsFixture.write(store) { transaction in
      try ExpenseEdits.create(MoneyReadsFixture.expense(1, 700, "EUR", on: "2026-11-21", note: "again"), today: Self.moment(hour: 15).today, in: &transaction)
    }
    history = try await MoneyReads.history(of: id, in: store)
    #expect(history.expense.entry?.isRemoved == false)
    #expect(history.expense.entry?.record.amountMinor == 700)
    #expect(history.expense.entry?.record.loggedAtMillis == created.loggedAtMillis, "the first logging time is kept")
    #expect(history.entries.map(\.action) == [.created], "a creation starts the history again")
    let duplicate = await Self.refusal(
      { transaction in
        try ExpenseEdits.create(MoneyReadsFixture.expense(1, 700, "EUR", on: "2026-11-21"), today: Self.moment(hour: 16).today, in: &transaction)
      }, in: store)
    guard case .expenseExists(id)? = duplicate else {
      Issue.record("a live id is not created twice, not \(String(describing: duplicate))")
      return
    }
  }

  @Test func shouldLeaveNoNoteOrMerchantOfADeletedExpenseInTheMainStore() async throws {
    let store = try await Self.budgeted()
    let expense = MoneyReadsFixture.expense(1, 1250, "EUR", on: "2026-11-20", merchant: "Zebrabakery", note: "Quokkalunch")
    try await MoneyReadsFixture.write(store) { transaction in try ExpenseEdits.create(expense, today: Self.moment(hour: 9).today, in: &transaction) }
    try await MoneyReadsFixture.write(store) { transaction in
      try ExpenseEdits.update(expense.id, at: Self.moment(hour: 10), in: &transaction) { $0.note = "Quokkadinner" }
    }
    try await MoneyReadsFixture.write(store) { transaction in try ExpenseEdits.delete(expense.id, in: &transaction) }
    let hits = try await store.read { transaction in
      var count = 0
      for table in ["field_state", "appended_item"] {
        for column in ["value", "item"] where try transaction.database.columns(in: table).contains(where: { $0.name == column }) {
          let sql = "SELECT COUNT(*) FROM \(table) WHERE CAST(\(column) AS TEXT) LIKE '%Zebrabakery%' OR CAST(\(column) AS TEXT) LIKE '%Quokka%'"
          count += try Int.fetchOne(transaction.database, sql: sql) ?? 0
        }
      }
      return count
    }
    #expect(hits == 0, "neither the merchant nor any note survives the deletion")
    let reading = try await store.read { try ExpenseRecord.read(id: expense.id, in: $0) }
    #expect(reading.entry?.isRemoved == true && reading.entry?.record.note == nil && reading.entry?.record.merchant == nil)
  }

  @Test func shouldPurgeAChangeRecordThisVersionCannotRead() async throws {
    let store = try await Self.budgeted()
    let id = MoneyReadsFixture.id(1)
    try await MoneyReadsFixture.write(store) { transaction in
      try ExpenseEdits.create(MoneyReadsFixture.expense(1, 100, "EUR", on: "2026-11-20"), today: Self.moment(hour: 9).today, in: &transaction)
      _ = try transaction.append(
        ExpenseChangeRecord.ref(AccrueStoreFixture.uniqueID(88)),
        item: ["expense": id.stored, "changes": .array([]), "split": .string("newer")])
    }
    let unreadable = try await store.read { try ExpenseChangeRecord.listing(in: $0).unreadable }
    #expect(unreadable == 1)
    try await MoneyReadsFixture.write(store) { transaction in try ExpenseEdits.delete(id, in: &transaction) }
    let remaining = try await store.read { transaction in
      try transaction.states(ofKind: AccrueKind.expenseChange.entityKind, scope: .vault).filter { if case .purged = $0.state { false } else { true } }.count
    }
    #expect(remaining == 0, "a newer device's change record of the expense is purged by its stored expense id")
  }

  @Test func shouldPurgeTheReceiptOfADeletedExpenseAndKeepAnotherExpensesReceipt() async throws {
    let store = try await Self.budgeted()
    let blob = try #require(BlobName(String(repeating: "ab", count: 32)))
    let kept = try #require(BlobName(String(repeating: "cd", count: 32)))
    let receipt = ReceiptRecord(id: AccrueStoreFixture.uniqueID(31), blob: blob, contentType: "image/jpeg", byteCount: 1200)
    let other = ReceiptRecord(id: AccrueStoreFixture.uniqueID(32), blob: kept, contentType: "image/jpeg", byteCount: 900)
    let expense = Self.expense(1, receipt: receipt.id)
    let second = Self.expense(2, receipt: other.id)
    try await MoneyReadsFixture.write(store) { transaction in
      try receipt.create(in: &transaction)
      try other.create(in: &transaction)
      try ExpenseEdits.create(expense, today: Self.moment(hour: 9).today, in: &transaction)
      try ExpenseEdits.create(second, today: Self.moment(hour: 9).today, in: &transaction)
    }

    try await MoneyReadsFixture.write(store) { transaction in try ExpenseEdits.delete(expense.id, in: &transaction) }

    let states = try await store.read { transaction in
      (
        deleted: try transaction.state(of: ReceiptRecord.ref(receipt.id), scope: .vault), kept: try ReceiptRecord.read(id: other.id, in: transaction).entry?.record,
        named: try Int.fetchOne(
          transaction.database, sql: "SELECT COUNT(*) FROM field_state WHERE CAST(value AS TEXT) LIKE ?", arguments: ["%\(blob.description)%"]) ?? 0
      )
    }
    guard case .purged? = states.deleted else {
      Issue.record("the deleted expense's receipt is purged, not \(String(describing: states.deleted))")
      return
    }
    #expect(states.named == 0, "no field of the vault names the deleted receipt's blob")
    #expect(states.kept == other, "another expense's receipt stays")
  }

  private static func expense(_ number: Int, receipt: UUID) -> ExpenseRecord {
    var expense = MoneyReadsFixture.expense(number, 1250, "EUR", on: "2026-11-20")
    expense.receipt = receipt
    return expense
  }

  @Test func shouldPurgeTheReceiptOfADeletedExpenseBeforeItsRecordArrives() async throws {
    let store = try await Self.budgeted()
    let expense = Self.expense(1, receipt: AccrueStoreFixture.uniqueID(33))
    try await MoneyReadsFixture.write(store) { transaction in try ExpenseEdits.create(expense, today: Self.moment(hour: 9).today, in: &transaction) }

    try await MoneyReadsFixture.write(store) { transaction in try ExpenseEdits.delete(expense.id, in: &transaction) }

    let state = try await store.read { transaction in try transaction.state(of: ReceiptRecord.ref(AccrueStoreFixture.uniqueID(33)), scope: .vault) }
    guard case .purged? = state else {
      Issue.record("a receipt not yet synced here is purged ahead of its arrival, not \(String(describing: state))")
      return
    }
  }

  @Test func shouldBringBackADeletedExpenseWithoutTheReceiptItsDeletionPurged() async throws {
    let store = try await Self.budgeted()
    let blob = try #require(BlobName(String(repeating: "ef", count: 32)))
    let receipt = ReceiptRecord(id: AccrueStoreFixture.uniqueID(34), blob: blob, contentType: "image/jpeg", byteCount: 10)
    let expense = Self.expense(1, receipt: receipt.id)
    try await MoneyReadsFixture.write(store) { transaction in
      try receipt.create(in: &transaction)
      try ExpenseEdits.create(expense, today: Self.moment(hour: 9).today, in: &transaction)
    }
    try await MoneyReadsFixture.write(store) { transaction in try ExpenseEdits.delete(expense.id, in: &transaction) }

    try await MoneyReadsFixture.write(store) { transaction in try ExpenseEdits.create(expense, today: Self.moment(hour: 11).today, in: &transaction) }

    let restored = try await store.read { transaction in try ExpenseRecord.read(id: expense.id, in: transaction).entry }
    #expect(restored?.isRemoved == false)
    #expect(restored?.record.receipt == nil, "no expense names a receipt whose record is purged")
    let other = Self.expense(2, receipt: AccrueStoreFixture.uniqueID(35))
    try await MoneyReadsFixture.write(store) { transaction in try ExpenseEdits.create(other, today: Self.moment(hour: 12).today, in: &transaction) }
    try await MoneyReadsFixture.write(store) { transaction in try ExpenseEdits.delete(other.id, in: &transaction) }
    let attached = Self.expense(2, receipt: AccrueStoreFixture.uniqueID(36))
    try await MoneyReadsFixture.write(store) { transaction in try ExpenseEdits.create(attached, today: Self.moment(hour: 14).today, in: &transaction) }
    let again = try await store.read { transaction in try ExpenseRecord.read(id: attached.id, in: transaction).entry?.record.receipt }
    #expect(again == AccrueStoreFixture.uniqueID(36), "a new receipt given when it is created again is kept")
  }

  @Test func shouldReEmitThePeriodWhenAnExpenseIsWritten() async throws {
    let store = try await Self.seeded()
    var iterator = MoneyReads.observePeriod(in: store, range: .week, anchor: nil, today: Self.today).makeAsyncIterator()
    let first = try #require(try await iterator.next())
    #expect(first.spend.spend(in: MoneyReadsFixture.currency("EUR"))?.totalMinor == 1200)
    try await MoneyReadsFixture.seed(store, [MoneyReadsFixture.expense(7, 300, "EUR", on: "2026-11-21")])
    let second = try #require(try await iterator.next())
    #expect(second.spend.spend(in: MoneyReadsFixture.currency("EUR"))?.totalMinor == 1500)
  }
}
