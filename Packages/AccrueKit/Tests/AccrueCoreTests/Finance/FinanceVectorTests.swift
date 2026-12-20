import Foundation
import ShadowCore
import ShadowStore
import Testing

@testable import AccrueCore

@Suite("Finance vectors", TestTimeLimit.standard)
struct FinanceVectorTests {
  @Test func shouldComputeTheMonthlyEquivalentAsTheReferenceAndRefuseANonPositiveInterval() async throws {
    try await FinanceVectors.check("monthly-equivalent.json", "monthlyEquivalentMinor") { input in
      let terms = try BillingTerms(
        frequency: StoredChoice(rawValue: try input["frequency"].string), customIntervalDays: try input["customIntervalDays"].optionalInt, billingDay: 1)
      return .minor(try terms.monthlyEquivalentMinor(of: Int64(try input["amountMinor"].int)))
    }
  }

  @Test func shouldStandAgainstTheMonthlyBudgetAsTheReference() async throws {
    try await FinanceVectors.check("budget.json", "budgetStanding") { input in
      let currency = try input["currency"].currency
      let today = try input["today"].localDate
      let limit = try input["budgetMinor"].optionalInt.map(Int64.init)
      let budget = BudgetRecord(id: BudgetRecord.monthlyID(for: currency), currency: currency, limitMinor: limit, period: .monthly, createdOn: today)
      let expenses = try input["expenses"].array.enumerated().map { index, item in
        try FinanceFixture.expense(index, amountMinor: Int64(try item["amountMinor"].int), currency: try item["currency"].currency, on: try item["occurredOn"].localDate)
      }
      let standing = try #require(try BudgetStandingsFixture.standings(BudgetStandingsFixture.book(budgets: [budget], expenses: expenses), today: today).budgets.first)
      guard let limit = standing.limitMinor, let left = standing.leftMinor else { return .object(["kind": .string("unset")]) }
      return .object([
        "kind": .string("set"), "budgetMinor": .minor(limit), "spentMinor": .minor(standing.spend.spentMinor), "leftMinor": .minor(left),
        "daysLeft": .int(standing.period.end.daysSinceEpoch - today.daysSinceEpoch + 1),
      ])
    }
  }

  @Test func shouldDeriveEachConfirmedCycleAndWriteItsExpenseOnce() async throws {
    try await FinanceVectors.check("cycle.json", "confirmSubscriptionCycle") { input in
      let shape = try input["subscription"]
      let frequency = try #require(SubscriptionFrequency(rawValue: try shape["frequency"].string))
      let currency = try shape["currency"].currency
      let subscription = try FinanceFixture.subscription(
        frequency: frequency, billingDay: try shape["billingDay"].int, customIntervalDays: try shape["customIntervalDays"].optionalInt,
        anchorOn: try shape["nextDueDate"].localDate, amountMinor: Int64(try shape["amountMinor"].int), currency: currency)
      let confirms = try input["confirms"].array.map { try $0.localDate }
      let store = try AccrueStore.openInMemory()
      try await store.write { transaction in
        try AccountSettingsRecord().create(in: &transaction)
        try MoneyReadsFixture.monthly(currency.code).create(in: &transaction)
        try subscription.create(in: &transaction)
      }
      var steps = [FixtureValue]()
      for (index, date) in confirms.enumerated() {
        let confirmation = CycleConfirmation(subscription: subscription.id, billingDate: date)
        let written = try await store.write { transaction in
          try SubscriptionCycles.confirm(confirmation, loggedAtMillis: Int64(index), in: &transaction)
        }
        let ledger = try await FinanceFixture.ledger(in: store)
        let schedule = try SubscriptionSchedule(subscription: subscription, confirmations: ledger.confirmations)
        #expect(ledger.expenses.contains { $0.id == SubscriptionCycles.expenseID(for: confirmation) })
        steps.append(
          .object([
            "inserted": .bool(written != nil), "nextDueDate": .string(schedule.nextDue.isoString), "lastConfirmedDate": .string(schedule.lastConfirmed?.isoString ?? ""),
          ]))
      }
      return .array(steps)
    }
  }

  @Test func shouldCoverEveryCurrencyTheReferenceAcceptsWithItsExponent() throws {
    let reference = try FinanceVectors.load(CurrencyFixture.self, "currencies.json")
    #expect(reference.codes.count == 19)
    for code in reference.codes {
      let currency = try FixtureValue.string(code).currency
      #expect(try ISO4217.exponent(of: currency) == reference.exponents[code], "\(code)")
    }
  }
}
