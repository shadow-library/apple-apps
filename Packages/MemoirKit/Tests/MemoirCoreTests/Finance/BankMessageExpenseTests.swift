import ShadowStore
import ShadowTestSupport
import Testing

@testable import MemoirCore

@Suite("Bank message expense imports", TestTimeLimit.standard)
struct BankMessageExpenseTests {
  private static let alert = "Sent Rs.2,450.50 From HDFC Bank A/C *1357 To Example Shop On 12/11/26 Ref 123456789012"

  @Test func shouldReadCompletedDebitAndGiveResendsTheSameID() throws {
    let debit = try #require(parsed(Self.alert))
    let resend = try #require(
      parsed("Sent INR 2450.50 From HDFC Bank A/C *1357\nTo Example Shop On 12/11/2026 Ref No. 123456789012. Not You? Call 18001234567/SMS BLOCK UPI to 7308000000"))
    #expect(debit.amountMinor == 245_050)
    #expect(debit.currency.code == "INR")
    #expect(debit.occurredOn.isoString == "2026-11-12")
    #expect(debit.merchant == "Example Shop")
    #expect(debit.referencedID != nil)
    #expect(resend == debit)
    let another = try #require(parsed("Sent Rs.2,450.50 From HDFC Bank A/C *1357 To Example Shop On 12/11/26 Ref 123456789013"))
    #expect(debit.referencedID != another.referencedID)
  }

  @Test(arguments: [
    "OTP 123456 to authorize a debit of INR 2450.50 at Example Shop.",
    "Use verification code 123456 to complete your purchase of INR 2450.50.",
    "Your debit of INR 2450.50 was declined.",
    "Your debit of INR 2450.50 is pending.",
    "Your debit of INR 2450.50 was reversed.",
  ])
  func shouldIgnoreAuthorizationMessagesAndUncompletedDebits(_ message: String) {
    #expect(BankMessageExpense.read(message) == .notADebit)
  }

  @Test func shouldReadCardAlertsWithoutTreatingMatchingPurchasesAsTheSameTransaction() throws {
    let debit = try #require(parsed("Rs.120.00 spent on HDFC Bank Card xx1357 at Example Shop on 2026-11-12:10:01:02."))
    #expect(debit.amountMinor == 12_000)
    #expect(debit.referencedID == nil)
  }

  @Test(arguments: [
    "INR 2450.50 credited to HDFC Bank A/C *1357 at Example Shop.",
    "Sent Rs.1.001 From HDFC Bank A/C *1357 To Example Shop On 12/11/26 Ref 123456789012",
    "Sent Rs.0.00 From HDFC Bank A/C *1357 To Example Shop On 12/11/26 Ref 123456789012",
    "Sent Rs.10 From HDFC Bank A/C *1357 To Example Shop On 31/11/26 Ref 123456789012",
    "Sent Rs.10 From HDFC Bank A/C *1357 To Example Shop On 12/11/26 Ref 123456",
    "Sent Rs.10 From HDFC Bank A/C *1357 To Example Shop On 12/11/26 Ref 123456789012 Transaction may be processed later.",
  ])
  func shouldRefuseUnsupportedOrInvalidAlerts(_ message: String) {
    #expect(BankMessageExpense.read(message) == .unsupported)
  }

  @Test func shouldSaveAReferencedExpenseOnceAndKeepItDeletedOnReimport() async throws {
    let expense = try referencedExpense()
    let stores = try MemoirStores.openInMemory()
    let issuer = MoneyReadsFixture.issuer(on: expense.occurredOn, hour: 12)
    let created = try await stores.main.write { transaction in
      try ExpenseEdits.createIfAbsent(expense, issuer: issuer, in: &transaction)
    }
    #expect(created == expense.id)
    let duplicate = try await stores.main.write { transaction in
      try ExpenseEdits.createIfAbsent(expense, issuer: issuer, in: &transaction)
    }
    #expect(duplicate == nil)
    let afterDeletion = try await stores.main.write { transaction in
      _ = try ExpenseEdits.delete(expense.id, issuer: issuer, in: &transaction)
      return try ExpenseEdits.createIfAbsent(expense, issuer: issuer, in: &transaction)
    }
    #expect(afterDeletion == nil)
    let historical = try await MoneyReads.history(of: expense.id, in: stores)
    #expect(historical.expense.entry?.isRemoved == true)
    #expect(historical.entries.count == 2)
  }

  @Test func shouldKeepAnExpenseRemovedWhenAnotherDeviceImportsBeforeReceivingTheDeletion() async throws {
    let expense = try referencedExpense()
    let replicas = try await CausalReplicas(CausalReplicaSetup(count: 2, registry: MemoirSchema.mainRegistry))
    let first = MoneyReadsFixture.issuer(on: expense.occurredOn, hour: 12)
    let second = MoneyReadsFixture.issuer(on: expense.occurredOn, hour: 13)
    _ = try await replicas.write(0) { transaction in
      try ExpenseEdits.createIfAbsent(expense, issuer: first, in: &transaction)
      try ExpenseEdits.delete(expense.id, issuer: first, in: &transaction)
    }
    await replicas.advanceClock(of: 1, by: .seconds(60))
    _ = try await replicas.write(1) { transaction in try ExpenseEdits.createIfAbsent(expense, issuer: second, in: &transaction) }
    try await replicas.settle()
    for index in 0..<2 {
      let entry = try await replicas.store(index).read { transaction in try ExpenseRecord.read(id: expense.id, in: transaction).entry }
      #expect(entry?.isRemoved == true)
    }
  }

  private func referencedExpense() throws -> ExpenseRecord {
    let debit = try #require(parsed(Self.alert))
    let id = try #require(debit.referencedID)
    let category = try #require(MoneyBook.uncategorised)
    return ExpenseRecord(
      id: id, amountMinor: debit.amountMinor, currency: debit.currency, occurredOn: debit.occurredOn, category: category, merchant: debit.merchant,
      loggedAtMillis: 0)
  }

  private func parsed(_ message: String) -> BankMessageExpense? {
    if case .debit(let debit) = BankMessageExpense.read(message) { return debit }
    return nil
  }
}
