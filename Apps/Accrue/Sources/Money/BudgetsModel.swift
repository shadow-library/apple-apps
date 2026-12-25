import AccrueCore
import Foundation
import Observation
import ShadowAppShell

/// Every live budget's current period for the account's day, followed as expenses and budgets change; a monthly budget's last twelve
/// months, and a budget deleted from its row.
@MainActor
@Observable
final class BudgetsModel {
  let standings = MoneyFeed<BudgetStandings>()
  let trend = MoneyFeed<BudgetTrend?>()
  /// The monthly budget the trend shows; nil for the first one.
  var trendBudget: UUID? {
    didSet { if trendBudget != oldValue { followTrend() } }
  }
  private(set) var working: Set<UUID> = []
  private(set) var failure: PresentedError?
  @ObservationIgnored let context: AccrueScreenContext
  @ObservationIgnored private var today: LocalDate?
  @ObservationIgnored private var runs = LatestRun()

  init(context: AccrueScreenContext) {
    self.context = context
  }

  func run() async {
    let run = runs.begin()
    stop()
    defer { if runs.isLatest(run) { stop() } }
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

  private func stop() {
    standings.stop()
    trend.stop()
    today = nil
  }

  func delete(_ id: UUID) async -> Bool {
    guard !working.contains(id) else { return false }
    working.insert(id)
    failure = nil
    defer { working.remove(id) }
    do {
      let today = try context.today().date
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
