import AccrueCore
import Foundation
import Observation
import ShadowAppShell
import ShadowCore
import ShadowStore

/// Savings and the goals they fill on the account's day, read in one transaction with the expenses a forecast names as what pushed a goal back and the
/// labels the owner gave the categories those and a lever name.
nonisolated struct SavingsSnapshot: Sendable, Equatable {
  let overview: SavingsOverview
  let causes: [UUID: ExpenseRecord]
  let labels: [CategoryKey: String]
  /// The currencies with a monthly budget, which a goal can be made in.
  let budgeted: [CurrencyCode]
  let purchased: Set<UUID>

  static func load(in transaction: ReadTransaction, today: LocalDate) throws -> SavingsSnapshot {
    let book = try SavingsBook.load(from: transaction)
    let overview = try SavingsOverview.make(book, today: today)
    let forecasts = overview.pots.flatMap(\.forecasts)
    var causes = [UUID: ExpenseRecord]()
    for case .pushedBack(_, let cause) in forecasts.map(\.state) {
      if let expense = try ExpenseRecord.read(id: cause, in: transaction).entry?.record { causes[cause] = expense }
    }
    let named = Set(forecasts.compactMap(\.lever?.category) + causes.values.map(\.category))
    var labels = [CategoryKey: String]()
    if !named.isEmpty {
      for record in try ExpenseCategoryRecord.listing(in: transaction).entries.map(\.record) where named.contains(record.categoryKey) {
        labels[record.categoryKey] = record.label
      }
    }
    return SavingsSnapshot(
      overview: overview, causes: causes, labels: labels, budgeted: book.budgets.assignments.budgets.currencies,
      purchased: Set(book.budgets.assignments.expenses.lazy.filter { $0.amountMinor > 0 }.compactMap(\.goal)))
  }

  /// The savings in `currency`, else the first ones.
  func pot(in currency: CurrencyCode?) -> SavingsPot? {
    overview.pot(in: currency) ?? overview.pots.first
  }

  func pot(holding goal: UUID) -> SavingsPot? {
    overview.pots.first { pot in pot.goals.contains { $0.id == goal } }
  }

  func goal(_ id: UUID) -> SavingsGoalRecord? {
    overview.pots.lazy.flatMap(\.goals).first { $0.id == id }
  }

  /// At most `SavingsRules.maximumActiveGoals` are active in one currency; two devices adding at once can leave more, which stay until one is finished or
  /// stopped.
  func canAddGoal(in currency: CurrencyCode) -> Bool {
    budgeted.contains(currency) && (overview.pot(in: currency)?.allocation.active.count ?? 0) < SavingsRules.maximumActiveGoals
  }

  /// The currencies a new goal can be in now.
  var goalCurrencies: [CurrencyCode] { budgeted.filter(canAddGoal(in:)) }

  /// The expense a forecast names as what pushed a goal back, by its note, its merchant or its category.
  func causeTitle(_ id: UUID) -> String? {
    causes[id].map { $0.note ?? $0.merchant ?? categoryName($0.category) }
  }

  func categoryName(_ key: CategoryKey) -> String {
    MoneyLabels.categoryName(key, label: labels[key])
  }

  func forecastLine(_ forecast: GoalForecast, currency: CurrencyCode, locale: Locale) -> String {
    guard !purchased.contains(forecast.goal) else { return GoalCopy.purchased }
    return GoalCopy.forecast(forecast, today: overview.today, currency: currency, cause: causeTitle, category: categoryName, locale: locale)
  }
}

extension SavingsPot {
  /// Every goal not deleted: the active ones in fill order, then the bought and abandoned ones.
  nonisolated var goals: [SavingsGoalRecord] { (allocation.active + allocation.settled).map(\.goal) }
}

/// Savings for one screen, followed through every commit and across the account's days.
@MainActor
@Observable
final class SavingsModel {
  let snapshot = MoneyFeed<SavingsSnapshot>()
  @ObservationIgnored let context: AccrueScreenContext
  @ObservationIgnored private var runs = LatestRun()

  init(context: AccrueScreenContext) {
    self.context = context
  }

  var value: SavingsSnapshot? { snapshot.state.value }

  func run() async {
    let run = runs.begin()
    defer { if runs.isLatest(run) { snapshot.stop() } }
    var followed: LocalDate?
    do {
      for try await today in context.observeToday() where today.date != followed {
        followed = today.date
        let store = context.store
        let date = today.date
        snapshot.follow { store.observeReads { transaction in try SavingsSnapshot.load(in: transaction, today: date) } }
      }
    } catch {
      snapshot.fail(error)
    }
  }
}

/// What a goal action came to, for the line under the goals.
nonisolated enum GoalActionNotice: Equatable, Sendable {
  case bought
  case abandoned
  case deleted
}

/// The goals screens' writes, each through `GoalEdits` in one write: reordering the active goals, marking one bought, giving one up and deleting one.
@MainActor
@Observable
final class GoalsModel {
  let savings: SavingsModel
  private(set) var working: Set<UUID> = []
  private(set) var failure: PresentedError?
  private(set) var notice: GoalActionNotice?
  @ObservationIgnored let context: AccrueScreenContext

  init(context: AccrueScreenContext) {
    self.context = context
    savings = SavingsModel(context: context)
  }

  func run() async {
    await savings.run()
  }

  /// SwiftUI's move of one goal (`onMove`), its destination an offset in the list before the move, as the index among the others.
  nonisolated static func target(from source: Int, to destination: Int) -> Int {
    destination > source ? destination - 1 : destination
  }

  /// The goal a move places the moved one after, among the goals listed: nil to move it first. The list holds only the goals of one currency, so the move
  /// names its neighbour (`GoalEdits.reorder(_:after:)`) and a goal in another currency between them keeps its place.
  nonisolated static func previous(of source: Int, to destination: Int, in listed: [UUID]) -> UUID? {
    var others = listed
    others.remove(at: source)
    let index = min(max(target(from: source, to: destination), 0), others.count)
    return index > 0 ? others[index - 1] : nil
  }

  @discardableResult
  func move(in currency: CurrencyCode, from sources: IndexSet, to destination: Int) async -> Bool {
    guard sources.count == 1, let source = sources.first, let listed = savings.value?.overview.pot(in: currency)?.allocation.active.map(\.id), listed.indices.contains(source)
    else {
      return false
    }
    let id = listed[source]
    let previous = Self.previous(of: source, to: destination, in: listed)
    guard previous != (source > 0 ? listed[source - 1] : nil) else { return false }
    return await perform(id) { _, transaction in
      _ = try GoalEdits.reorder(id, after: previous, in: &transaction)
      return nil
    }
  }

  @discardableResult
  func markBought(_ id: UUID) async -> Bool {
    await perform(id) { _, transaction in
      _ = try GoalEdits.markBought(id, in: &transaction)
      return .bought
    }
  }

  @discardableResult
  func abandon(_ id: UUID) async -> Bool {
    await perform(id) { _, transaction in
      _ = try GoalEdits.abandon(id, in: &transaction)
      return .abandoned
    }
  }

  @discardableResult
  func delete(_ id: UUID) async -> Bool {
    await perform(id) { _, transaction in
      try GoalEdits.delete(id, in: &transaction)
      return .deleted
    }
  }

  func dismissNotice() {
    notice = nil
  }

  private func perform(_ id: UUID, _ body: @escaping @Sendable (EditMoment, inout WriteTransaction) throws -> GoalActionNotice?) async -> Bool {
    guard !working.contains(id) else { return false }
    working.insert(id)
    failure = nil
    notice = nil
    defer { working.remove(id) }
    do {
      notice = try await context.writer.write(body)
      return true
    } catch {
      failure = WritingErrors.presented(error)
      return false
    }
  }
}
