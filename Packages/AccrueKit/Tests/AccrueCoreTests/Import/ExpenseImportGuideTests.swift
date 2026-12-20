import Foundation
import ShadowCore
import ShadowStore
import Testing

@testable import AccrueCore

@Suite("Expense import guide", TestTimeLimit.quick)
struct ExpenseImportGuideTests {
  private typealias I = ExpenseImportFixture

  @Test func shouldShowAnExampleTheImporterReads() async throws {
    let store = try await I.store([MoneyReadsFixture.monthly("USD")])
    let guide = try await ExpenseImporter.guide(today: I.today, in: store)
    let example = try #require(guide.components(separatedBy: "```json\n").last?.components(separatedBy: "```").first)
    let file = try ExpenseImportFile.read(Data(example.utf8), today: I.today)
    let row = try #require(file.rows.first)
    #expect(file.rows.count == 1 && file.problems.isEmpty)
    #expect(row.amountMinor == 4_250 && row.currency == I.usd && row.merchant == "Market Hall")
    let plan = try await ExpenseImporter.plan(file, in: store)
    #expect(plan.items.map(\.category.key) == ["groceries"] && plan.items.allSatisfy { !$0.needsBudget })
  }

  @Test func shouldNameTheOwnersCurrenciesAndLiveCategories() async throws {
    let store = try await I.store([
      MoneyReadsFixture.main(), MoneyReadsFixture.monthly("USD"), ExpenseCategoryRecord(key: MoneyReadsFixture.category("pets"), label: "Cat\nthings"),
      ExpenseCategoryRecord(key: MoneyReadsFixture.category("travel"), label: "Travel", archived: true),
    ])
    let guide = try await ExpenseImporter.guide(today: I.today, in: store)
    #expect(guide.contains("My budgets are in these currencies: EUR, USD."))
    #expect(guide.contains("- `pets`: Cat things\n"), "a label never breaks the list")
    #expect(guide.contains("- `groceries`\n") && !guide.contains("travel"))
    #expect(guide.contains("not after 2026-11-21"))
    let bare = try await ExpenseImporter.guide(today: I.today, in: try await I.store([]))
    #expect(bare.contains("these currencies: none yet."))
  }

  @Test func shouldTellTheAgentWhatToCorrectByPosition() throws {
    let file = try I.file(I.row(), I.row("soon"), I.row("2026-11-03", "1.234"), #"{"date":"2026-11-03","amount":"1"}"#)
    let text = ExpenseImportGuide.corrections(file.problems)
    #expect(text.contains("- Expense 2: `date` is \"soon\", not a YYYY-MM-DD date."))
    #expect(text.contains("- Expense 3: `amount` cannot be read."))
    #expect(text.contains("- Expense 4: `currency` is missing."))
    #expect(!text.contains("Expense 1:"))
  }
}
