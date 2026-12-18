import AccrueCore
import Foundation
import Observation
import ShadowAppShell

/// Every live budget's current period for the account's day, followed as expenses, budgets and rates change; a monthly
/// budget's last twelve months, and any budget but Home deleted from its row.
@MainActor
@Observable
final class BudgetsModel {
  let standings = MoneyFeed<BudgetStandings?>()
  let trend = MoneyFeed<BudgetTrend?>()
  /// The monthly budget the trend shows; nil for Home.
  var trendBudget: UUID? {
    didSet { if trendBudget != oldValue { followTrend() } }
  }
  private(set) var working: Set<UUID> = []
  private(set) var failure: PresentedError?
  @ObservationIgnored let context: AccrueScreenContext
  @ObservationIgnored private var today: LocalDate?

  init(context: AccrueScreenContext) {
    self.context = context
  }

  func run() async {
    defer {
      standings.stop()
      trend.stop()
      today = nil
    }
    do {
      for try await today in context.observeToday() where today.date != self.today {
        self.today = today.date
        let store = context.store
        let date = today.date
        standings.follow { MoneyReads.observeBudgetStandings(in: store, today: date) }
        followTrend()
      }
    } catch {
      standings.fail(error)
      trend.fail(error)
    }
  }

  /// Home's currency, when it is not the account's: two devices set the vault up in different currencies, and Home kept the first.
  var homeCurrencyDiffers: CurrencyCode? {
    guard let standings = standings.state.value ?? nil, let home = standings.homeBudget, home.budget.currency != standings.home else { return nil }
    return home.budget.currency
  }

  func delete(_ id: UUID) async -> Bool {
    guard id != HomeBudget.id, !working.contains(id) else { return false }
    working.insert(id)
    failure = nil
    defer { working.remove(id) }
    do {
      let today = try await context.today().date
      try await context.writer.write { _, transaction in try BudgetEdits.delete(id, today: today, in: &transaction) }
      return true
    } catch {
      failure = WritingErrors.presented(error)
      return false
    }
  }

  private func followTrend() {
    guard let today else { return }
    let store = context.store
    let budget = trendBudget
    trend.follow { MoneyReads.observeTrend(of: budget, in: store, today: today) }
  }
}
