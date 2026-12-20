import Foundation
import ShadowCore
import ShadowStore
import Testing

@testable import AccrueCore

/// `ACCRUE_UITEST_SCENARIOS_RECORD=1 swift test --package-path Packages/AccrueKit --filter AccrueUITestScenarioFingerprintTests` rewrites the
/// fingerprints; every other run only compares.
@Suite("Shadow Accrue UI test scenario fingerprints", TestTimeLimit.property)
struct AccrueUITestScenarioFingerprintTests {
  @Test("should seed the same content twice, whatever the store's clock reads, and match its recorded fingerprint", arguments: AccrueUITestScenario.allCases)
  func shouldMatchTheRecordedFingerprint(scenario: AccrueUITestScenario) async throws {
    let first = try await SeededScenario.seed(scenario)
    let second = try await SeededScenario.seed(scenario, storeClock: scenario.anchor.addingTimeInterval(3 * 86_400 + 1.5))
    let lines = try await ScenarioFingerprint.lines(of: first.store)

    #expect(try await ScenarioFingerprint.lines(of: second.store) == lines)
    let digest = try await ScenarioFingerprint.sha256(of: first.store)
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
    let before = try await ScenarioFingerprint.sha256(of: seeded.store)
    let food = AccrueUITestScenario.dayTurn.recordID(.expense, "food-today")

    try await seeded.store.write { transaction in try ExpenseRecord.edit(id: food, in: &transaction) { $0.merchant = "Noodle Bar on the corner" } }

    #expect(try await ScenarioFingerprint.sha256(of: seeded.store) != before)
  }

  @Test("should hold two years of daily expenses across euros, kroner and five trips, every ended period closed by the rules, and three goals")
  func shouldHoldALargeVault() async throws {
    let scenario = AccrueUITestScenario.largeVault
    let seeded = try await SeededScenario.seed(scenario)
    try await seeded.expectNothingAfterTheAnchor()
    try await seeded.expectClosesAgreeWithTheRules()
    let book = try await seeded.store.read { transaction in try BudgetBook.load(from: transaction) }
    let expenses = book.assignments.expenses
    let days = Set(expenses.map(\.occurredOn))

    #expect(expenses.count > 1_500)
    #expect(days.count == seeded.today.days(since: try UITestContent.date(2024, 6, 1)))
    #expect(book.budgets.live.count == 7)
    #expect(book.closes.count == 24 + 24 + 4)
    #expect(Set(book.closes.values.filter { $0.depositedMinor > 0 }.map(\.currency)) == [UITestContent.euro, UITestContent.kroner])
    #expect(book.closes.values.contains { close in close.limitMinor.map { close.spentMinor > $0 } == true })
    #expect(try await seeded.closable(at: scenario.anchor).isEmpty)
    let pots = try await SavingsReads.overview(in: seeded.store, today: seeded.today).pots
    #expect(pots.map(\.forecasts.count).reduce(0, +) == 3)
    #expect(pots.count == 2 && pots.allSatisfy { $0.balance.balanceMinor > 0 })
  }
}
