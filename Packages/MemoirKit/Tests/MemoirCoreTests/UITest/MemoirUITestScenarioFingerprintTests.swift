import Foundation
import ShadowCore
import ShadowStore
import Testing

@testable import MemoirCore

/// `MEMOIR_UITEST_SCENARIOS_RECORD=1 swift test --package-path Packages/MemoirKit --filter MemoirUITestScenarioFingerprintTests` rewrites the
/// fingerprints; every other run only compares.
@Suite("Memoir UI test scenario fingerprints", TestTimeLimit.property)
struct MemoirUITestScenarioFingerprintTests {
  @Test("should seed the same content twice, whatever the store's clock reads, and match its recorded fingerprint", arguments: MemoirUITestScenario.allCases)
  func shouldMatchTheRecordedFingerprint(scenario: MemoirUITestScenario) async throws {
    let first = try await SeededScenario.seed(scenario)
    let second = try await SeededScenario.seed(scenario, storeClock: scenario.anchor.addingTimeInterval(3 * 86_400 + 1.5))
    let lines = try await ScenarioFingerprint.lines(of: first.stores)

    #expect(try await ScenarioFingerprint.lines(of: second.stores) == lines)
    let digest = try await ScenarioFingerprint.sha256(of: first.stores)
    let url = ScenarioFingerprint.fixtureURL(of: scenario)
    if ScenarioFingerprint.isRecording {
      try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
      try Data("\(digest)\n".utf8).write(to: url, options: .atomic)
      return
    }
    let recorded = try? String(contentsOf: url, encoding: .utf8).trimmingCharacters(in: .whitespacesAndNewlines)
    #expect(
      recorded == digest,
      """
      The \(scenario.rawValue) scenario no longer seeds the content Fixtures/uitest-scenarios/\(scenario.rawValue).sha256 records. If the change is meant, \
      rerun with \(ScenarioFingerprint.recordVariable)=1 and commit the new fingerprint.
      """)
  }

  @Test("should fingerprint a change to any seeded value")
  func shouldFingerprintAChange() async throws {
    let seeded = try await SeededScenario.seed(.dayTurn)
    let before = try await ScenarioFingerprint.sha256(of: seeded.stores)
    let food = MemoirUITestScenario.dayTurn.recordID(.expense, "food-today")

    try await seeded.stores.main.write { transaction in try ExpenseRecord.edit(id: food, in: &transaction) { $0.merchant = "Noodle Bar on the corner" } }

    #expect(try await ScenarioFingerprint.sha256(of: seeded.stores) != before)
  }

  @Test("should hold two years of daily expenses across Home, kroner and five trips, every ended period closed by the rules, and three goals")
  func shouldHoldALargeVault() async throws {
    let scenario = MemoirUITestScenario.largeVault
    let seeded = try await SeededScenario.seed(scenario)
    try await seeded.expectCleanReplay()
    try await seeded.expectClosesAgreeWithTheRules()
    let book = try await seeded.stores.main.read { transaction in try BudgetBook.load(from: transaction) }
    let expenses = book.assignments.expenses
    let days = Set(expenses.map(\.occurredOn))

    #expect(expenses.count > 1_500)
    #expect(days.count == seeded.today.days(since: try UITestContent.date(2024, 6, 1)))
    #expect(book.liveBudgets(today: seeded.today).count == 7)
    #expect(book.deposits.count == 24 + 24 + 4)
    #expect(book.deposits.values.contains { $0.rate != nil })
    #expect(try await seeded.replayed().money.closes.values.contains { $0.outcome == .over10 || $0.outcome == .over25 })
    #expect(try await seeded.closable(at: scenario.anchor).isEmpty)
    let overview = try #require(try await SavingsReads.overview(in: seeded.stores, today: seeded.today))
    #expect(overview.forecasts.count == 3)
    #expect(overview.balance.balanceMinor > 0)
  }
}
