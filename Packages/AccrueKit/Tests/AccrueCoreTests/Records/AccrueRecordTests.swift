import Foundation
import ShadowCore
import ShadowStore
import Testing

@testable import AccrueCore

@Suite("Shadow Accrue records", TestTimeLimit.quick)
struct AccrueRecordTests {
  private static let id = AccrueStoreFixture.uuid("0190f3a0-0000-7000-8000-0000000000c1")

  private func roundTrip<Record: AccrueRecord>(_ record: Record, in store: VaultStore) async throws {
    _ = try await store.write { transaction in try record.create(in: &transaction) }
    let read = try await store.read { transaction in try Record.read(record.ref, in: transaction) }
    #expect(read == .readable(AccrueEntry(record: record, isRemoved: false)), "\(Record.kind.rawValue) did not round-trip")
  }

  private func expense(rate: ExpenseRate? = nil) throws -> ExpenseRecord {
    ExpenseRecord(
      id: Self.id, amountMinor: 1_250, currency: try AccrueStoreFixture.currency("JPY"), occurredOn: try AccrueStoreFixture.date("2026-11-20"),
      category: try AccrueStoreFixture.category("groceries"), merchant: "Corner shop", rate: rate, loggedAtMillis: 1_763_600_000_000)
  }

  private func subscription(note: String? = nil) throws -> SubscriptionRecord {
    SubscriptionRecord(
      id: Self.id, name: "Music", note: note, amountMinor: 999, currency: try AccrueStoreFixture.currency("EUR"), frequency: .known(.monthly), billingDay: 3,
      anchorOn: try AccrueStoreFixture.date("2026-11-20"), category: try AccrueStoreFixture.category("groceries"), reminderLead: .known(.oneWeek))
  }

  @Test func shouldRoundTripEveryRecordKind() async throws {
    let store = try AccrueStore.openInMemory()
    let day = try AccrueStoreFixture.date("2026-11-20")
    let eur = try AccrueStoreFixture.currency("EUR")
    let jpy = try AccrueStoreFixture.currency("JPY")
    let groceries = try AccrueStoreFixture.category("groceries")
    try await roundTrip(try expense(rate: ExpenseRate(rate: try AccrueStoreFixture.decimal("0.0061"), date: day, quote: eur)), in: store)
    try await roundTrip(try subscription(), in: store)
    try await roundTrip(ExpenseCategoryRecord(key: groceries, label: "Groceries"), in: store)
    try await roundTrip(ReceiptRecord(id: Self.id, blob: try #require(BlobName(String(repeating: "ab", count: 32))), contentType: "image/jpeg", byteCount: 2_048), in: store)
    try await roundTrip(FxRateRecord(base: jpy, quote: eur, date: day, rate: try AccrueStoreFixture.decimal("0.0061")), in: store)
    try await roundTrip(AccountSettingsRecord(defaultCurrency: eur, enabledCurrencies: [eur, jpy], timeZone: "Europe/Oslo"), in: store)
    try await roundTrip(
      InsightScheduleRecord(question: "What changed this month?", minuteOfDay: 135, setAt: ZonedFields(date: day, minuteOfDay: 600, second: 0)), in: store)
    try await roundTrip(
      InsightRecord(
        id: Self.id, job: "job", question: "What changed?", answer: "Groceries rose.", patterns: ["Three shops a month."],
        suggestions: [
          InsightSuggestion(kind: .known(.reviewCategory), target: "groceries", text: "Look at the largest shop."),
          InsightSuggestion(kind: .unknown("merge_budgets"), target: "x", text: "From a newer build."),
        ], limitationNote: "One month of data.", citations: [.known(.expenses), .unknown("income")], model: "model", promptVersion: "v1", createdMillis: 9), in: store)
  }

  @Test func shouldWriteOnlyTheMembersAnEditChanged() async throws {
    let store = try AccrueStore.openInMemory()
    let subscription = try subscription(note: "Family plan")
    _ = try await store.write { transaction in try subscription.create(in: &transaction) }
    let changes = try await store.write { transaction in
      try SubscriptionRecord.edit(id: subscription.id, in: &transaction) { subscription in
        subscription.name = "Music and films"
        subscription.note = nil
      }
    }
    #expect(changes.count == 1)
    #expect(changes.first.map { Set($0.fields.keys) } == ["name", "note"])
    #expect(changes.first?.fields["note"] == .null)
    let read = try await store.read { transaction in try SubscriptionRecord.read(id: subscription.id, in: transaction) }
    var expected = try self.subscription()
    expected.name = "Music and films"
    #expect(read.entry?.record == expected)
    let unchanged = try await store.write { transaction in try SubscriptionRecord.edit(id: subscription.id, in: &transaction) { $0.name = "Music and films" } }
    #expect(unchanged.isEmpty)
  }

  @Test func shouldRefuseEditingARecordThatIsNotThere() async throws {
    let store = try AccrueStore.openInMemory()
    let ref = SubscriptionRecord.ref(AccrueStoreFixture.subscription)
    await #expect(throws: StoreError.self) { try await store.write { transaction in try SubscriptionRecord.edit(ref, in: &transaction) { $0.name = "Music" } } }
    await #expect(throws: StoreError.self) { try await store.write { transaction in try SubscriptionRecord.remove(ref, in: &transaction) } }
    await #expect(throws: StoreError.self) { try await store.write { transaction in try SubscriptionRecord.restore(ref, in: &transaction) } }
    #expect(try await store.pendingChanges(limit: 10).isEmpty)
  }

  @Test func shouldFillAnAbsentFirstWriterFieldOnceAndNeverChangeIt() async throws {
    let store = try AccrueStore.openInMemory()
    let expense = try expense()
    _ = try await store.write { transaction in try expense.create(in: &transaction) }
    let rate = ExpenseRate(rate: try AccrueStoreFixture.decimal("0.0061"), date: expense.occurredOn, quote: try AccrueStoreFixture.currency("EUR"))
    _ = try await store.write { transaction in try ExpenseRecord.edit(id: expense.id, in: &transaction) { $0.rate = rate } }
    let usd = try AccrueStoreFixture.currency("USD")
    let otherRate = ExpenseRate(rate: try AccrueStoreFixture.decimal("0.0062"), date: expense.occurredOn, quote: rate.quote)
    let refusals: [(field: String, change: @Sendable (inout ExpenseRecord) -> Void)] = [
      ("currency", { $0.currency = usd }), ("rate", { $0.rate = otherRate }), ("rate", { $0.rate = nil }), ("logged_at_millis", { $0.loggedAtMillis += 1 }),
    ]
    for (field, change) in refusals {
      let outcome = try await store.write { transaction -> String? in
        do throws(AccrueRecordError) {
          try ExpenseRecord.edit(id: expense.id, in: &transaction, change)
          return nil
        } catch {
          guard case .firstWriterField(_, let refused) = error else { return "unexpected \(error)" }
          return refused
        }
      }
      #expect(outcome == field)
    }
    let read = try await store.read { transaction in try ExpenseRecord.read(id: expense.id, in: transaction) }
    #expect(read.entry?.record.rate == rate)
    #expect(read.entry?.record.currency == expense.currency)
  }

  @Test func shouldKeepTheZoneAnExpenseWasLoggedInForGood() async throws {
    let store = try AccrueStore.openInMemory()
    var expense = try expense()
    expense.loggedZone = "Europe/Oslo"
    let logged = expense
    _ = try await store.write { transaction in try logged.create(in: &transaction) }

    let refused = try await store.write { transaction -> String? in
      do throws(AccrueRecordError) {
        try ExpenseRecord.edit(id: logged.id, in: &transaction) { $0.loggedZone = "Asia/Tokyo" }
        return nil
      } catch {
        guard case .firstWriterField(_, let field) = error else { return "unexpected \(error)" }
        return field
      }
    }

    #expect(refused == "logged_zone")
    let read = try await store.read { transaction in try ExpenseRecord.read(id: logged.id, in: transaction) }
    #expect(read.entry?.record.loggedZone == "Europe/Oslo")
  }

  @Test func shouldKeepABudgetsTripReductionAndReadItAsOffWhenAbsent() async throws {
    let store = try AccrueStore.openInMemory()
    let budget = BudgetRecord(
      id: Self.id, name: "Dirhams", currency: try AccrueStoreFixture.currency("AED"), limitMinor: 800_000, period: .monthly,
      createdOn: try AccrueStoreFixture.date("2026-11-01"), reducesForTrips: true)
    try await roundTrip(budget, in: store)

    var off = budget
    off.reducesForTrips = false
    #expect(off.members.values[BudgetField.reducesForTrips.rawValue] == nil, "written only while on, so a write that makes sure Home exists never turns it off")
    _ = try await store.write { transaction in try BudgetRecord.edit(id: budget.id, in: &transaction) { $0.reducesForTrips = false } }
    let read = try await store.read { transaction in try BudgetRecord.read(id: budget.id, in: transaction) }
    #expect(read.entry?.record.reducesForTrips == false)

    let home = BudgetRecord(id: HomeBudget.id, currency: try AccrueStoreFixture.currency("INR"), period: .monthly, createdOn: try AccrueStoreFixture.date("2026-11-01"))
    try await roundTrip(home, in: store)
    let absent = try await store.read { transaction in try BudgetRecord.read(id: HomeBudget.id, in: transaction) }
    #expect(absent.entry?.record.reducesForTrips == false)
  }

  @Test func shouldRemoveAndRestoreARecord() async throws {
    let store = try AccrueStore.openInMemory()
    let subscription = try subscription()
    _ = try await store.write { transaction in try subscription.create(in: &transaction) }
    _ = try await store.write { transaction in try SubscriptionRecord.remove(subscription.ref, in: &transaction) }
    #expect(try await store.read { transaction in try SubscriptionRecord.read(subscription.ref, in: transaction) }.entry?.isRemoved == true)
    _ = try await store.write { transaction in try SubscriptionRecord.edit(subscription.ref, in: &transaction) { $0.note = "Shared" } }
    let restore = try await store.write { transaction in try SubscriptionRecord.restore(subscription.ref, in: &transaction) }
    #expect(restore.fields.keys.sorted() == ["removed"])
    let listing = try await store.read { transaction in try SubscriptionRecord.listing(in: transaction) }
    #expect(listing.entries == [AccrueEntry(record: try self.subscription(note: "Shared"), isRemoved: false)])
    #expect(listing.unreadable == 0)
  }

  @Test func shouldKeepTheFirstRateEitherDeviceRecorded() async throws {
    let clock = AccrueTestClock()
    let first = try AccrueStore.openInMemory(wallClock: clock.function)
    let second = try AccrueStore.openInMemory(wallClock: clock.function)
    let date = try AccrueStoreFixture.date("2026-11-20")
    let jpy = try AccrueStoreFixture.currency("JPY")
    let eur = try AccrueStoreFixture.currency("EUR")
    _ = try await second.write { transaction in try FxRateRecord(base: jpy, quote: eur, date: date, rate: try AccrueStoreFixture.decimal("0.0061")).create(in: &transaction) }
    clock.advance()
    _ = try await first.write { transaction in try FxRateRecord(base: jpy, quote: eur, date: date, rate: try AccrueStoreFixture.decimal("0.0062")).create(in: &transaction) }
    try await AccrueStoreFixture.exchange(first, second)
    for store in [first, second] {
      let read = try await store.read { transaction in try FxRateRecord.read(key: .fxRate(base: jpy, quote: eur, date: date), in: transaction) }
      #expect(read.entry?.record.rate == (try AccrueStoreFixture.decimal("0.0061")))
    }
  }

  @Test func shouldCountARecordWithAMalformedFieldAsUnreadable() async throws {
    let store = try AccrueStore.openInMemory()
    let ref = SubscriptionRecord.ref(AccrueStoreFixture.subscription)
    _ = try await store.write { transaction in try transaction.set(ref, ["name": 7, "removed": false]) }
    let read = try await store.read { transaction in try SubscriptionRecord.read(ref, in: transaction) }
    #expect(read == .unreadable(.invalid(field: "name")))
    #expect(try await store.read { transaction in try SubscriptionRecord.listing(in: transaction) }.unreadable == 1)
  }

  @Test func shouldAcceptOnlyCanonicalValueSpellings() {
    for text in ["0", "12", "-3", "0.5", "-0.25", "72.45", "1000000"] { #expect(DecimalText(text)?.text == text) }
    for text in ["", "-0", "+1", "01", "1.", ".5", "1.50", "0.0", "1e5", "1,5", " 1", String(repeating: "1", count: 41)] { #expect(DecimalText(text) == nil, "\(text)") }
    for code in ["EUR", "JPY"] { #expect(CurrencyCode(code)?.code == code) }
    for code in ["eur", "EU", "EURO", "E1R"] { #expect(CurrencyCode(code) == nil) }
    for key in ["groceries", "eating_out", "a1"] { #expect(CategoryKey(key)?.key == key) }
    for key in ["", "Groceries", "eating-out", String(repeating: "a", count: 33)] { #expect(CategoryKey(key) == nil) }
    #expect(BlobName(String(repeating: "0f", count: 32)) != nil)
    for name in [String(repeating: "0F", count: 32), String(repeating: "0f", count: 31), String(repeating: "g", count: 64)] { #expect(BlobName(name) == nil) }
  }
}
