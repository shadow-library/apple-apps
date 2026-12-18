import Foundation
import ShadowCore
import ShadowStore
import ShadowText
import Testing

@testable import AccrueCore

@Suite("Insight read assembly", TestTimeLimit.quick)
struct InsightAssemblyTests {
  private static let question = "why do I spend so much on Fridays?"
  private static let today = InsightHarness.day("2026-11-21")

  private func assemble(_ records: [any AccrueRecord], budget: Int = InsightAssembler.defaultBudget) async throws -> InsightAssembly {
    let store = try AccrueStore.openInMemory()
    try await MoneyReadsFixture.seed(store, records)
    return try await InsightAssembler(store: store, budget: budget).assemble(question: Self.question, today: Self.today)
  }

  private func prompt(_ assembly: InsightAssembly) -> String {
    InsightPrompt.user(question: Self.question, context: assembly.context)
  }

  private func rows(_ name: String, in assembly: InsightAssembly) throws -> [OrderedJSON] {
    try #require(assembly.context.objectValue?[name]?.arrayValue)
  }

  @Test func shouldNeverSendANoteOrAReceipt() async throws {
    let text = prompt(try await assemble(try InsightHarness.records()))
    for secret in [InsightHarness.expenseNote, InsightHarness.subscriptionNote, InsightHarness.receipt.lowercasedString, "note", "receipt"] {
      #expect(!text.contains(secret), "\(secret) reached the prompt")
    }
    #expect(text.contains("Corner Shop"), "the merchant is part of what was spent")
  }

  @Test func shouldDescribeEachExpenseWithItsAmountsAsDecimals() async throws {
    let assembly = try await assemble(try InsightHarness.records())
    let expenses = try rows("expenses", in: assembly)
    let home = HomeBudget.id.lowercasedString
    #expect(
      expenses.map(\.jsonText) == [
        #"{"date":"2026-11-19","amount":"12.50","currency":"USD","homeAmount":null,"categoryId":"food","category":"food","merchant":null,"budgetId":"\#(home)"}"#,
        #"{"date":"2026-11-20","amount":"20.00","currency":"EUR","homeAmount":"20.00","categoryId":"pets","category":"Cat things","merchant":"Corner Shop","budgetId":"\#(home)"}"#,
      ], "oldest first; an amount without a rate has no home amount")
    #expect(assembly.context.objectValue?["profile"]?.jsonText == #"{"today":"2026-11-21","homeCurrency":"EUR","expensesFrom":null}"#)
  }

  @Test func shouldSendBudgetsSubscriptionsAndSavingsAsTheScreensShowThem() async throws {
    let assembly = try await assemble(try InsightHarness.records())
    let budgets = try rows("budgets", in: assembly)
    #expect(budgets.map { $0.objectValue?["name"]?.stringValue } == ["Home", "Lisbon"])
    #expect(budgets.map { $0.objectValue?["kind"]?.stringValue } == ["monthly", "trip"])
    #expect(budgets.first?.objectValue?["spent"] == .string("20.00") && budgets.first?.objectValue?["left"] == .string("980.00"))
    #expect(
      try rows("subscriptions", in: assembly).map(\.jsonText) == [
        #"{"id":"\#(InsightHarness.subscription.lowercasedString)","name":"Films","amount":"14.99","currency":"USD","frequency":"monthly","everyDays":null,"categoryId":"subs","active":true,"nextDue":"2026-11-24"}"#
      ])
    #expect(
      try rows("savings", in: assembly).map(\.jsonText) == [
        #"{"entity":"balance","amount":"0.00","currency":"EUR"}"#,
        #"{"entity":"goal","id":"\#(InsightHarness.goal.lowercasedString)","name":"Bike","target":"900.00","currency":"EUR","targetDate":"2027-03-01"}"#,
      ])
    #expect(assembly.dataClasses == InsightReadClass.allCases)
  }

  @Test func shouldNameTheTargetsEachKindOfSuggestionMayPointAt() async throws {
    var bought = SavingsFixture.goal(9, target: 1_000, rank: "k", state: .bought)
    bought.name = "Bought"
    let assembly = try await assemble(try InsightHarness.records() + [bought])
    #expect(assembly.targets[.adjustBudget] == [HomeBudget.id.lowercasedString, InsightHarness.trip.lowercasedString])
    #expect(assembly.targets[.reviewSubscription] == [InsightHarness.subscription.lowercasedString])
    #expect(assembly.targets[.adjustGoal] == [InsightHarness.goal.lowercasedString], "a bought goal is no target, nor is it sent")
    #expect(!prompt(assembly).contains("Bought"))
    let categories = try #require(assembly.targets[.reviewCategory])
    #expect(categories.isSuperset(of: ["pets", "food", "subs", "uncat"]))
  }

  @Test func shouldLeaveOutWhatADeletedRecordHeld() async throws {
    let store = try AccrueStore.openInMemory()
    try await MoneyReadsFixture.seed(store, try InsightHarness.records())
    try await MoneyReadsFixture.write(store) { transaction in
      _ = try ExpenseEdits.delete(MoneyReadsFixture.id(1), in: &transaction)
      _ = try SubscriptionEdits.delete(InsightHarness.subscription, in: &transaction)
    }
    let assembly = try await InsightAssembler(store: store).assemble(question: Self.question, today: Self.today)
    #expect(!prompt(assembly).contains("Corner Shop") && !prompt(assembly).contains("Films"))
    #expect(assembly.targets[.reviewSubscription] == [] && !assembly.dataClasses.contains(.subscriptions))
  }

  @Test func shouldNarrowTheWindowUntilThePromptFitsTheBudget() async throws {
    let expenses = (0..<400).map { day in MoneyReadsFixture.expense(1_000 + day, 420, "EUR", on: InsightHarness.day("2026-11-21", plus: -day).isoString) }
    let records: [any AccrueRecord] = [MoneyReadsFixture.settings()] + expenses
    let whole = try await assemble(records)
    #expect(whole.windowStart == nil)
    #expect(try rows("expenses", in: whole).count == 400)

    let budget = prompt(whole).utf16.count / 4
    let narrowed = try await assemble(records, budget: budget)
    #expect(prompt(narrowed).utf16.count <= budget)
    #expect(narrowed.windowStart == Self.today.adding(days: -90))
    #expect(try rows("expenses", in: narrowed).count == 91)
    #expect(prompt(narrowed).contains(#""expensesFrom":"2026-08-23""#), "the model is told the window")
    await #expect(throws: InsightError.self) { _ = try await assemble(records, budget: 200) }
  }

  @Test func shouldWriteAmountsAsDecimalsInEachCurrencysOwnPlaces() async throws {
    let amounts: [(minor: Int64, code: String, text: String)] = [
      (123_456, "EUR", "1234.56"), (5, "EUR", "0.05"), (50, "EUR", "0.50"), (1_500, "JPY", "1500"), (1_500, "KWD", "1.500"), (7, "KWD", "0.007"), (700, "ZZZ", "700"),
    ]
    let expenses = amounts.enumerated().map { index, amount in MoneyReadsFixture.expense(index + 1, amount.minor, amount.code, on: "2026-11-\(10 + index)") }
    let assembly = try await assemble([MoneyReadsFixture.settings()] + expenses)
    #expect(try rows("expenses", in: assembly).map { $0.objectValue?["amount"] } == amounts.map { .string($0.text) })
  }
}
