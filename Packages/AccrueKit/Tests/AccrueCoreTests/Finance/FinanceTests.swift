import Foundation
import ShadowCore
import ShadowStore
import Testing

@testable import AccrueCore

@Suite("Finance", TestTimeLimit.quick)
struct FinanceTests {
  private static func code(_ text: String) throws -> CurrencyCode { try AccrueStoreFixture.currency(text) }
  private static func date(_ text: String) throws -> LocalDate { try AccrueStoreFixture.date(text) }

  private static func refusal(_ body: () throws -> Void) -> FinanceError? {
    do {
      try body()
      return nil
    } catch let error as FinanceError {
      return error
    } catch {
      return .store("not a finance error: \(error)")
    }
  }

  @Test func shouldKnowTheExponentOfCurrenciesWithZeroThreeAndFourDecimals() throws {
    #expect(try ISO4217.exponent(of: try Self.code("JPY")) == 0)
    #expect(try ISO4217.exponent(of: try Self.code("KRW")) == 0)
    #expect(try ISO4217.exponent(of: try Self.code("KWD")) == 3)
    #expect(try ISO4217.exponent(of: try Self.code("TND")) == 3)
    #expect(try ISO4217.exponent(of: try Self.code("CLF")) == 4)
    #expect(try ISO4217.exponent(of: try Self.code("EUR")) == 2)
    #expect(Self.refusal { _ = try ISO4217.exponent(of: try! Self.code("XAU")) } == .unknownCurrency(try Self.code("XAU")))
    #expect(ISO4217.codes.count == ISO4217.exponents.count)
  }

  @Test func shouldAddMoneyOnlyInOneCurrencyAndWithinInt64() throws {
    let eur = try Self.code("EUR")
    let usd = try Self.code("USD")
    #expect(try MoneyAmount.sum([MoneyAmount(amountMinor: 1, currency: eur), MoneyAmount(amountMinor: -3, currency: eur)], in: eur).amountMinor == -2)
    #expect(Self.refusal { _ = try MoneyAmount(amountMinor: 1, currency: eur).adding(MoneyAmount(amountMinor: 1, currency: usd)) } == .currencyMismatch(eur, usd))
    #expect(Self.refusal { _ = try MoneyAmount(amountMinor: .max, currency: eur).adding(MoneyAmount(amountMinor: 1, currency: eur)) } == .overflow)
    #expect(Self.refusal { _ = try MoneyAmount(amountMinor: .min, currency: eur).subtracting(MoneyAmount(amountMinor: 1, currency: eur)) } == .overflow)
  }

  @Test func shouldRefuseACustomIntervalOfZeroOrLessAndAnUnknownFrequency() throws {
    #expect(Self.refusal { _ = try BillingTerms(frequency: .known(.custom), customIntervalDays: 0, billingDay: 1) } == .customIntervalNotPositive(0))
    #expect(Self.refusal { _ = try BillingTerms(frequency: .known(.custom), customIntervalDays: -3, billingDay: 1) } == .customIntervalNotPositive(-3))
    #expect(Self.refusal { _ = try BillingTerms(frequency: .unknown("fortnightly"), customIntervalDays: nil, billingDay: 1) } == .unknownFrequency("fortnightly"))
    #expect(Self.refusal { _ = try BillingTerms(frequency: .known(.monthly), customIntervalDays: nil, billingDay: 32) } == .billingDayOutOfRange(32))
    #expect(try BillingTerms(frequency: .known(.weekly), customIntervalDays: 0, billingDay: 1).frequency == .weekly)
    let terms = try BillingTerms(frequency: .known(.weekly), customIntervalDays: nil, billingDay: 1)
    #expect(Self.refusal { _ = try terms.monthlyEquivalentMinor(of: .max) } == .overflow)
    #expect(Self.refusal { _ = try terms.nextDueDate(after: .latest) } == .dateOutOfRange)
  }

  @Test func shouldLetTheLatestConfirmedCycleWinInAnyOrder() throws {
    let subscription = try FinanceFixture.subscription(frequency: .monthly, billingDay: 31, anchorOn: try Self.date("2026-01-31"), amountMinor: 999, currency: try Self.code("EUR"))
    let other = CycleConfirmation(subscription: AccrueStoreFixture.subscription, billingDate: try Self.date("2027-01-31"))
    let dates = try ["2026-01-31", "2026-03-31", "2026-02-28"].map { CycleConfirmation(subscription: subscription.id, billingDate: try Self.date($0)) }
    for order in [dates, dates.reversed(), [dates[1], dates[0], dates[2]]] {
      let schedule = try SubscriptionSchedule(subscription: subscription, confirmations: order + [other])
      #expect(schedule.lastConfirmed == (try Self.date("2026-03-31")))
      #expect(schedule.nextDue == (try Self.date("2026-04-30")))
    }
    let fresh = try SubscriptionSchedule(subscription: subscription, confirmations: [])
    #expect(fresh.nextDue == subscription.anchorOn)
    #expect(fresh.lastConfirmed == nil)
    var moved = subscription
    moved.anchorOn = try Self.date("2026-06-15")
    let afterMove = try SubscriptionSchedule(subscription: moved, confirmations: dates)
    #expect(afterMove.nextDue == moved.anchorOn)
    #expect(afterMove.lastConfirmed == (try Self.date("2026-03-31")))
    var broken = subscription
    broken.frequency = .known(.custom)
    broken.customIntervalDays = 0
    #expect(Self.refusal { _ = try SubscriptionSchedule(subscription: broken, confirmations: dates) } == .customIntervalNotPositive(0))
  }

  @Test func shouldConfirmACycleOnceAndRefuseAMissingOrRemovedSubscription() async throws {
    let store = try AccrueStore.openInMemory()
    let usd = try Self.code("USD")
    let anchor = try Self.date("2026-01-15")
    let subscription = try FinanceFixture.subscription(frequency: .monthly, billingDay: 15, anchorOn: anchor, amountMinor: 1_999, currency: usd)
    let confirmation = CycleConfirmation(subscription: subscription.id, billingDate: anchor)
    try await store.write { transaction in
      try AccountSettingsRecord().create(in: &transaction)
      try MoneyReadsFixture.monthly(subscription.currency.code).create(in: &transaction)
      try subscription.create(in: &transaction)
    }
    let first = try await store.write { transaction in try SubscriptionCycles.confirm(confirmation, loggedAtMillis: 10, in: &transaction) }
    let expense = try #require(first)
    #expect(expense.id == derivedID("com.shadow.library.accruecore.subscription-cycle-expense", "\(subscription.id.lowercasedString)|2026-01-15"))
    #expect(expense.amountMinor == 1_999 && expense.currency == usd && expense.occurredOn == anchor && expense.note == nil, "the subscription's note is not copied")
    _ = try await store.write { transaction in try ExpenseRecord.remove(expense.ref, in: &transaction) }
    let second = try await store.write { transaction in try SubscriptionCycles.confirm(confirmation, loggedAtMillis: 11, in: &transaction) }
    #expect(second == nil)
    #expect(try await FinanceFixture.ledger(in: store).expenses.isEmpty)

    let unknown = CycleConfirmation(subscription: AccrueStoreFixture.subscription, billingDate: anchor)
    #expect(try await Self.refusal(confirming: unknown, in: store) == .subscriptionAbsent(AccrueStoreFixture.subscription))
    _ = try await store.write { transaction in try SubscriptionRecord.remove(subscription.ref, in: &transaction) }
    let next = CycleConfirmation(subscription: subscription.id, billingDate: try Self.date("2026-02-15"))
    #expect(try await Self.refusal(confirming: next, in: store) == .subscriptionAbsent(subscription.id))
  }

  @Test func shouldWriteACycleExpenseAsItsSeedAndReadEachSeededFieldFromItUntilAnEditWritesThatField() async throws {
    let store = try AccrueStore.openInMemory()
    let eur = try Self.code("EUR")
    let anchor = try Self.date("2026-01-15")
    let subscription = try FinanceFixture.subscription(frequency: .monthly, billingDay: 15, anchorOn: anchor, amountMinor: 1_999, currency: eur)
    let confirmation = CycleConfirmation(subscription: subscription.id, billingDate: anchor)
    let moment = MoneyReadsFixture.moment(on: FinanceFixture.today)
    try await store.write { transaction in
      try AccountSettingsRecord().create(in: &transaction)
      try MoneyReadsFixture.monthly(subscription.currency.code).create(in: &transaction)
      try subscription.create(in: &transaction)
    }
    let confirmed = try await store.write { transaction in try SubscriptionCycles.confirm(confirmation, loggedAtMillis: 10, in: &transaction) }
    let expense = try #require(confirmed)
    let seed = ExpenseCycleSeed(subscription: subscription.id, amountMinor: 1_999, occurredOn: anchor, category: subscription.category)
    #expect(expense.cycle == seed && expense.note == nil)
    #expect(try await FinanceFixture.heldWords(["Plan"], in: store).isEmpty, "the subscription's note is not copied anywhere")
    #expect(try await Self.storedFields(of: expense.ref, in: store) == ["currency": true, "cycle": true, "logged_at_millis": true], "no register and no removal")
    #expect(try await Self.read(expense.id, in: store) == expense)

    _ = try await store.write { transaction in try ExpenseEdits.update(expense.id, at: moment, in: &transaction) { $0.amountMinor = 1_500 } }
    #expect(try await Self.storedFields(of: expense.ref, in: store)["amount_minor"] == true, "an edit writes only the field it moves")
    #expect(try await Self.storedFields(of: expense.ref, in: store)["occurred_on"] == nil)
    var edited = expense
    edited.amountMinor = 1_500
    #expect(try await Self.read(expense.id, in: store) == edited, "the written amount beats the seed; the rest still follows it")
    _ = try await store.write { transaction in try ExpenseEdits.update(expense.id, at: moment, in: &transaction) { $0.note = "Gift for Ana" } }
    #expect(try await FinanceFixture.heldWords(["Gift for Ana"], in: store) == ["Gift for Ana"])

    let moved = await #expect(throws: StoreError.self) {
      try await store.write { transaction in _ = try ExpenseEdits.update(expense.id, at: moment, in: &transaction) { $0.cycle = nil } }
    }
    guard case .aborted(FinanceError.expenseFieldFixed("cycle"))? = moved else {
      throw FinanceTestFailure("expected the seed to be fixed, got \(String(describing: moved))")
    }

    _ = try await store.write { transaction in try ExpenseEdits.delete(expense.id, in: &transaction) }
    #expect(try await Self.storedFields(of: expense.ref, in: store)["note"] == false, "the deletion clears the owner's note with a null")
    #expect(try await FinanceFixture.heldWords(["Gift for Ana", "Plan"], in: store).isEmpty, "no stored field or change record keeps the owner's words")
    let deleted = try #require(try await Self.read(expense.id, in: store))
    #expect(deleted.note == nil && deleted.amountMinor == 1_500 && deleted.cycle == seed)

    var withoutSeed = edited
    withoutSeed.cycle = nil
    let recreated = withoutSeed
    _ = try await store.write { transaction in try ExpenseEdits.create(recreated, today: moment.today, in: &transaction) }
    #expect(try await Self.read(expense.id, in: store) == edited, "the re-created expense keeps its seed")
  }

  @Test func shouldReadAnExpenseWithoutASeedOnlyFromItsFieldsAndRefuseANullAmount() async throws {
    let store = try AccrueStore.openInMemory()
    let eur = try Self.code("EUR")
    let plain = try FinanceFixture.expense(1, amountMinor: 700, currency: eur, on: try Self.date("2026-01-15"))
    try await store.write { transaction in try plain.create(in: &transaction) }
    #expect(try await Self.read(plain.id, in: store) == plain)
    try await store.write { transaction in _ = try transaction.set(plain.ref, [ExpenseField.amountMinor.rawValue: .null]) }
    let reading = try await store.read { transaction in try ExpenseRecord.read(id: plain.id, in: transaction) }
    #expect(reading == .unreadable(.invalid(field: ExpenseField.amountMinor.rawValue)))
  }

  private static func read(_ id: UUID, in store: VaultStore) async throws -> ExpenseRecord? {
    try await store.read { transaction in try ExpenseRecord.read(id: id, in: transaction).entry?.record }
  }

  /// Each stored field of the entity, true when it holds a value and false when it holds null.
  private static func storedFields(of ref: EntityRef, in store: VaultStore) async throws -> [String: Bool] {
    try await store.read { transaction -> [String: Bool] in
      guard case .record(let record)? = try transaction.state(of: ref, scope: .vault) else { return [:] }
      return Dictionary(uniqueKeysWithValues: record.fields.map { ($0.key.value, !$0.value.value.isNull) })
    }
  }

  private static func refusal(confirming confirmation: CycleConfirmation, in store: VaultStore) async throws -> FinanceError? {
    try await store.write { transaction -> FinanceError? in
      do throws(FinanceError) {
        try SubscriptionCycles.confirm(confirmation, loggedAtMillis: 1, in: &transaction)
        return nil
      } catch {
        return error
      }
    }
  }
}

private struct FinanceTestFailure: Error, CustomStringConvertible {
  let description: String

  init(_ description: String) {
    self.description = description
  }
}
