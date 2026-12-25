import AccrueCore
import Foundation
import Observation
import ShadowAppShell
import ShadowStore

@MainActor
@Observable
final class ExpenseDetailModel {
  /// What was deleted on this screen; `restorable` is known once the deletion is written, and is what undo brings back.
  struct Deletion {
    let snapshot: ExpenseRecord
    var restorable: DeletedExpense?

    var canUndo: Bool { restorable?.canRestore ?? (snapshot.receipt == nil) }
  }

  struct HistoryLine: Identifiable, Equatable {
    let id: String
    let text: String
    let when: String
    var isRefund = false
  }

  let id: UUID
  let history = MoneyFeed<ExpenseHistory>()
  let book = MoneyFeed<MoneyBook>()
  let budgetBook = MoneyFeed<BudgetBook>()
  let goals = MoneyFeed<[SavingsGoalRecord]>()
  /// Every budget record, deleted ones included, so a change of budget in the history names the budget it left.
  let budgets = MoneyFeed<[BudgetRecord]>()
  private var recordedDeletion: Deletion?
  /// Set while an undo is written; the read showing the expense again ends the deletion, so a later delete elsewhere shows as gone, never undoable.
  private var isRestoring = false
  private(set) var isWorking = false
  private(set) var failure: PresentedError?
  @ObservationIgnored let context: AccrueScreenContext

  init(id: UUID, context: AccrueScreenContext) {
    self.id = id
    self.context = context
  }

  func run() async {
    let store = context.store
    async let expense: Void = history.consume(MoneyReads.observeHistory(of: id, in: store)) { [weak self] history in self?.settle(history) }
    async let money: Void = book.consume(store.observeReads { transaction in try MoneyBook.load(from: transaction) })
    async let budgetRecords: Void = budgets.consume(store.observeReads { transaction in try BudgetRecord.listing(in: transaction).entries.map(\.record) })
    async let counted: Void = budgetBook.consume(store.observeReads { transaction in try BudgetBook.load(from: transaction) })
    async let goalRecords: Void = goals.consume(store.observeReads { transaction in try SavingsGoalRecord.listing(in: transaction).entries.map(\.record) })
    _ = await (expense, money, budgetRecords, counted, goalRecords)
  }

  /// The deletion made here, until the read shows the expense again, so neither the delete nor its undo flashes "no longer here".
  var deletion: Deletion? { expense == nil ? recordedDeletion : nil }

  var expense: ExpenseRecord? {
    guard case .readable(let entry) = history.state.value?.expense, !entry.isRemoved else { return nil }
    return entry.record
  }

  /// The history has loaded and holds no expense under this id: deleted elsewhere, or never synced to this device.
  var isGone: Bool {
    guard let history = history.state.value else { return false }
    return expense == nil && recordedDeletion == nil && !history.expense.isUnreadable
  }

  /// The budget the expense counts in; nil while loading.
  var assignment: BudgetAssignment? { budgetBook.state.value?.assignments.assignments[id] }

  /// No budget counts the expense, as when its budget was deleted.
  var isUnbudgeted: Bool { expense != nil && budgetBook.state.value != nil && assignment == nil }

  var chargeName: String? {
    guard let shown = expense ?? recordedDeletion?.snapshot else { return nil }
    return book.state.value?.chargeName(of: shown)
  }

  func fromSavings(locale: Locale) -> String? {
    guard let expense, let part = expense.fromSavingsMinor, part > 0 else { return nil }
    return MoneyText.formatted(part, expense.currency, locale: locale)
  }

  var goalName: String? {
    guard let goal = expense?.goal, let goals = goals.state.value else { return nil }
    return goals.first { $0.id == goal }?.name ?? String(localized: "A deleted goal", table: "Money")
  }

  func deletionNotes(locale: Locale) -> [String] {
    guard let expense else { return [] }
    var notes = [String]()
    if let part = fromSavings(locale: locale) { notes.append(String(localized: "\(part) goes back to savings.", table: "Money")) }
    if expense.cycle != nil { notes.append(String(localized: "Its subscription charge stays confirmed and isn’t due again.", table: "Money")) }
    if let budgetBook = budgetBook.state.value, let assignment, let budget = budgetBook.budgets.budget(assignment.budget) {
      let override = expense.cycle.flatMap { budgetBook.assignments.subscriptions[$0.subscription]?.budget }
      let closed = ExpenseEdits.closedPeriod(of: expense, subscriptionOverride: override, budgets: budgetBook.budgets, closed: Set(budgetBook.closes.keys))
      if let closed { notes.append(BudgetCopy.closedPeriod(closed, budget: budget, locale: locale)) }
    }
    return notes
  }

  var refundedMinor: Int64? {
    guard expense != nil, let refunded = book.state.value?.refundedMinor[id], refunded > 0 else { return nil }
    return refunded
  }

  var refund: ExpenseRefundState? {
    guard let expense else { return nil }
    return ExpenseRefundState(expense, refundedMinor: refundedMinor)
  }

  var amountBeforeRefund: Int64? {
    guard let expense, let run = book.state.value?.latestRefundRunMinor[id] else { return nil }
    return expense.amountMinor + run
  }

  var canRefund: Bool { (expense?.amountMinor ?? 0) > 0 }

  func categoryName(_ key: CategoryKey) -> String {
    MoneyLabels.categoryName(key, label: book.state.value?.categoryLabels[key])
  }

  func delete() async {
    guard let expense, deletion == nil, !isWorking else { return }
    let id = id
    isWorking = true
    failure = nil
    recordedDeletion = Deletion(snapshot: expense)
    defer { isWorking = false }
    do {
      recordedDeletion?.restorable = try await context.writer.write { _, transaction in try ExpenseEdits.delete(id, in: &transaction) }
    } catch {
      recordedDeletion = nil
      failure = WritingErrors.presented(error)
    }
  }

  func undo() async {
    guard let restorable = deletion?.restorable, restorable.canRestore, !isWorking else { return }
    isWorking = true
    failure = nil
    isRestoring = true
    defer { isWorking = false }
    do {
      _ = try await context.writer.write { _, transaction in try ExpenseEdits.restore(restorable, in: &transaction) }
    } catch {
      isRestoring = false
      failure = WritingErrors.presented(error)
    }
  }

  private func settle(_ history: ExpenseHistory) {
    guard isRestoring, case .readable(let entry) = history.expense, !entry.isRemoved else { return }
    isRestoring = false
    recordedDeletion = nil
  }

  func historyLines(locale: Locale) -> [HistoryLine] {
    guard let history = history.state.value else { return [] }
    let currency = expense?.currency ?? deletion?.snapshot.currency
    let zone = context.clock.deviceZone()
    return history.entries.flatMap { entry in
      let when = MoneyDates.moment(millis: entry.instantMillis, in: zone, locale: locale)
      return describe(entry.action, currency: currency, locale: locale).enumerated().map { index, line in
        HistoryLine(id: "\(entry.id.uuidString)-\(index)", text: line.text, when: when, isRefund: line.isRefund)
      }
    }
  }

  private func describe(_ action: ExpenseHistoryAction, currency: CurrencyCode?, locale: Locale) -> [(text: String, isRefund: Bool)] {
    let plain = { (text: String) in (text: text, isRefund: false) }
    switch action {
    case .created: return [plain(String(localized: "Created", table: "Money"))]
    case .cycleConfirmed:
      guard let chargeName else { return [plain(String(localized: "Subscription charge confirmed", table: "Money"))] }
      return [plain(String(localized: "\(chargeName) charge confirmed", table: "Money"))]
    case .refunded(let from, let to, let changes):
      let others = changes.filter { if case .amount = $0 { false } else { true } }.map { plain(describe($0, currency: currency, locale: locale)) }
      return [(text: Self.refundLine(from: from, to: to, currency: currency, locale: locale), isRefund: true)] + others
    case .updated(let changes) where !changes.isEmpty: return changes.map { plain(describe($0, currency: currency, locale: locale)) }
    case .updated: return [plain(String(localized: "Edited", table: "Money"))]
    }
  }

  private static func refundLine(from: Int64, to: Int64, currency: CurrencyCode?, locale: Locale) -> String {
    let before = formatted(from, currency, locale)
    let after = formatted(to, currency, locale)
    guard to > 0 else { return String(localized: "Refunded in full (\(before) → \(after))", table: "Money") }
    return String(localized: "Refunded \(formatted(from - to, currency, locale)) (\(before) → \(after))", table: "Money")
  }

  private static func formatted(_ minor: Int64, _ currency: CurrencyCode?, _ locale: Locale) -> String {
    currency.map { MoneyText.formatted(minor, $0, locale: locale) } ?? String(minor)
  }

  private func describe(_ change: ExpenseFieldChange, currency: CurrencyCode?, locale: Locale) -> String {
    let amount = { (minor: Int64) in currency.map { MoneyText.formatted(minor, $0, locale: locale) } ?? String(minor) }
    let quoted = { (text: String) in String(localized: "“\(text)”", table: "Money") }
    switch change {
    case .amount(let from, let to): return Self.moved(String(localized: "Amount", table: "Money"), amount(from), amount(to))
    case .occurredOn(let from, let to):
      return Self.moved(String(localized: "Date", table: "Money"), MoneyDates.text(from, locale: locale), MoneyDates.text(to, locale: locale))
    case .category(let from, let to): return Self.moved(String(localized: "Category", table: "Money"), categoryName(from), categoryName(to))
    case .note(let from, let to): return Self.moved(String(localized: "Note", table: "Money"), from.map(quoted), to.map(quoted))
    case .merchant(let from, let to): return Self.moved(String(localized: "Merchant", table: "Money"), from.map(quoted), to.map(quoted))
    case .budget(let from, let to): return Self.moved(String(localized: "Budget", table: "Money"), from.map(budgetName), to.map(budgetName))
    case .fromSavings(let from, let to): return Self.moved(String(localized: "From savings", table: "Money"), from.map(amount), to.map(amount))
    case .goal: return Self.moved(String(localized: "Savings goal", table: "Money"), nil, nil)
    }
  }

  func budgetName(_ id: UUID) -> String {
    guard let record = budgets.state.value?.first(where: { $0.id == id }) else { return String(localized: "A budget not on this device", table: "Money") }
    return BudgetCopy.name(of: record)
  }

  private static func moved(_ field: String, _ from: String?, _ to: String?) -> String {
    switch (from, to) {
    case (nil, nil): String(localized: "\(field) changed", table: "Money")
    case (nil, let to?): String(localized: "\(field) added: \(to)", table: "Money")
    case (let from?, nil): String(localized: "\(field) removed (was \(from))", table: "Money")
    case (let from?, let to?): String(localized: "\(field) \(from) → \(to)", table: "Money")
    }
  }
}

extension AccrueReading {
  fileprivate var isUnreadable: Bool {
    guard case .unreadable = self else { return false }
    return true
  }
}
