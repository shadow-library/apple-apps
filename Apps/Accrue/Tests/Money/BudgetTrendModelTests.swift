import AccrueCore
import Foundation
import ShadowAppShell
import Testing

@testable import Accrue

@MainActor
@Suite("Budget trend", TestTimeLimit.standard)
struct BudgetTrendModelTests {
  @Test("should show Home's last months until another monthly budget is picked, and Home's again after")
  func followsThePickedBudget() async throws {
    let context = try await MoneyFixture.context(budgetMinor: 50_000)
    try await MoneyFixture.expense(context, 800, on: TestClock.day(-10), note: "Last month")
    let model = BudgetsModel(context: context)
    let running = Task { await model.run() }
    defer { running.cancel() }

    let trend = try #require(try await MoneyFixture.loaded(model.trend, "the trend") { $0 != nil })
    #expect(trend.months.count == BudgetTrend.monthCount && trend.budget.isHome)
    let content = BudgetTrendContent(trend, locale: MoneyFixture.english)
    let february = try #require(content.bars.first { $0.month == LocalDate(isoString: "2026-02-01") })
    #expect(february.label == "Feb")
    #expect(february.accessibilityLabel == "February 2026")
    #expect(february.accessibilityValue == "€8.00 of €500.00")

    let kroner = try await BudgetFixture.create(context, BudgetDraft(name: "Kroner", currency: MoneyFixture.krone, limitMinor: 40_000, period: .monthly))
    _ = try await MoneyFixture.loaded(model.trend, "the kroner budget offered") { $0?.monthlyBudgets.count == 2 }
    model.trendBudget = kroner
    let picked = try #require(try await MoneyFixture.loaded(model.trend, "the kroner trend") { $0?.budget.id == kroner })
    #expect(picked.months.count == 1, "a budget made this month has one month")

    model.trendBudget = nil
    _ = try await MoneyFixture.loaded(model.trend, "Home's trend again") { $0?.budget.isHome == true }
  }

  @Test("should follow the trend as expenses are written, and keep the pick made before the first read")
  func followsWrites() async throws {
    let context = try await MoneyFixture.context()
    let kroner = try await BudgetFixture.create(context, BudgetDraft(name: "Kroner", currency: MoneyFixture.krone, limitMinor: 40_000, period: .monthly))
    let model = BudgetsModel(context: context)
    model.trendBudget = kroner
    #expect(model.trend.state.value == nil, "nothing is read before the account's day is known")
    let running = Task { await model.run() }
    defer { running.cancel() }

    let empty = try #require(try await MoneyFixture.loaded(model.trend, "the kroner trend") { $0 != nil })
    #expect(empty.budget.id == kroner)
    try await MoneyFixture.expense(context, 12_000, MoneyFixture.krone)
    _ = try await MoneyFixture.loaded(model.trend, "the spending in the trend") { trend in
      trend.map { BudgetTrendContent($0, locale: MoneyFixture.english).bars.contains { $0.accessibilityValue.contains("120.00") } } ?? false
    }
  }

  @Test("should show no trend before the account has a home currency")
  func waitsForAHomeCurrency() async throws {
    let model = BudgetsModel(context: try await MoneyFixture.context(home: nil))
    let running = Task { await model.run() }
    defer { running.cancel() }
    try await TestClock.until("the trend is read") { model.trend.state.value != nil }
    #expect(model.trend.state == .loaded(nil))
  }
}
