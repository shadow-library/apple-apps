import Foundation
import MemoirCore
import Observation
import ShadowAppShell
import ShadowStore

@MainActor
@Observable
final class ExpenseDetailModel {
  /// What was deleted on this screen, kept so undo can write it again: the core re-creates a deleted id with the currency, rate and logging time of its
  /// first write (`ExpenseEdits.create`), and the note and merchant the deletion cleared come from here.
  struct Deletion: Equatable {
    let snapshot: ExpenseRecord
    let source: ExpenseSource
    let canUndo: Bool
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
  /// Every budget record, deleted ones included, so a change of budget in the history names the budget it left.
  let budgets = MoneyFeed<[BudgetRecord]>()
  private var recordedDeletion: Deletion?
  /// Set while an undo is written; the read showing the expense again ends the deletion, so a later delete elsewhere shows as gone, never undoable.
  private var isRestoring = false
  private(set) var isWorking = false
  private(set) var failure: PresentedError?
  @ObservationIgnored let context: MemoirScreenContext

  init(id: UUID, context: MemoirScreenContext) {
    self.id = id
    self.context = context
  }

  func run() async {
    let stores = context.stores
    async let expense: Void = history.consume(MoneyReads.observeHistory(of: id, in: stores)) { [weak self] history in self?.settle(history) }
    async let money: Void = book.consume(stores.main.observeReads { transaction in try MoneyBook.load(from: transaction) })
    async let budgetRecords: Void = budgets.consume(stores.main.observeReads { transaction in try BudgetRecord.listing(in: transaction).entries.map(\.record) })
    async let standings: Void = budgetBook.consume(stores.main.observeReads { transaction in try BudgetBook.load(from: transaction) })
    _ = await (expense, money, budgetRecords, standings)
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

  var home: CurrencyCode? { book.state.value?.home }

  /// The rate the expense converts at, when it converts into the home currency through one.
  var rate: DecimalText? {
    guard let expense, let book = book.state.value, let home = book.home, expense.currency != home else { return nil }
    return HomeConverter(home: home, rates: book.rates).rate(for: expense)
  }

  /// The expense converts at a rate the owner entered for it.
  var isManualRate: Bool {
    guard let expense, let home else { return false }
    return expense.currency != home && expense.manualRate?.quote == home
  }

  /// The expense against the budget it counts in; nil when it is in that budget's currency, so no rate concerns it.
  var inBudget: ExpenseInBudget? {
    guard let expense else { return nil }
    return budgetBook.state.value?.inBudget(expense)
  }

  /// Still waiting for a rate its budget needs, which the owner can enter by hand once the bank's would have been published.
  func offersRateEntry(today: LocalDate) -> Bool {
    guard let expense, inBudget?.isAwaitingRate == true else { return false }
    return expense.occurredOn < today.adding(days: -Self.rateGraceDays) ?? today
  }

  var deviceToday: LocalDate {
    MoneyDates.localDate(millis: MemoirClock.millis(context.clock.now()), in: context.clock.deviceZone()) ?? .earliest
  }

  /// The bank publishes a working day's rate that afternoon; a holiday's comes as the next working day's, so two days pass before the rate is late.
  static let rateGraceDays = 2

  var source: ExpenseSource {
    for entry in history.state.value?.entries ?? [] {
      if case .created(let source) = entry.action { return source }
    }
    return .manual
  }

  /// A confirmed subscription cycle's expense, under its derived id.
  var isCycleExpense: Bool {
    history.state.value?.entries.contains { if case .cycleConfirmed = $0.action { true } else { false } } ?? false
  }

  var canUndoDelete: Bool {
    guard let expense else { return false }
    return expense.receipt == nil && !isCycleExpense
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
    MoneyLabels.categoryName(key, label: book.state.value?.categoryRecords.first { $0.categoryKey == key }?.label)
  }

  func delete() async {
    guard let expense, deletion == nil, !isWorking else { return }
    let deleted = Deletion(snapshot: expense, source: source, canUndo: canUndoDelete)
    let id = id
    isWorking = true
    failure = nil
    recordedDeletion = deleted
    defer { isWorking = false }
    do {
      _ = try await context.writer.write { issuer, transaction in try ExpenseEdits.delete(id, issuer: issuer, in: &transaction) }
    } catch {
      recordedDeletion = nil
      failure = WritingErrors.presented(error)
    }
  }

  func undo() async {
    guard let deletion, deletion.canUndo, !isWorking else { return }
    isWorking = true
    failure = nil
    isRestoring = true
    defer { isWorking = false }
    do {
      _ = try await context.writer.write { issuer, transaction in
        try ExpenseEdits.create(deletion.snapshot, source: deletion.source, issuer: issuer, in: &transaction).expense
      }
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
    return history.entries.flatMap { entry in
      let when = MoneyDates.moment(millis: entry.instantMillis, offsetMinutes: entry.utcOffsetMinutes, locale: locale)
      return describe(entry.action, currency: currency, locale: locale).enumerated().map { index, line in
        HistoryLine(id: "\(entry.command.uuidString)-\(index)", text: line.text, when: when, isRefund: line.isRefund)
      }
    }
  }

  private func describe(_ action: ExpenseHistoryAction, currency: CurrencyCode?, locale: Locale) -> [(text: String, isRefund: Bool)] {
    let plain = { (text: String) in (text: text, isRefund: false) }
    switch action {
    case .created: return [plain(String(localized: "Created", table: "Money"))]
    case .deleted: return [plain(String(localized: "Deleted", table: "Money"))]
    case .cycleConfirmed: return [plain(String(localized: "Subscription charge confirmed", table: "Money"))]
    case .receiptScanned: return [plain(String(localized: "Receipt scanned", table: "Money"))]
    case .refunded(let from, let to, let changes):
      let others = changes.filter { if case .amount = $0 { false } else { true } }.map { plain(describe($0, currency: currency, locale: locale)) }
      return [(text: Self.refundLine(from: from, to: to, currency: currency, locale: locale), isRefund: true)] + others
    case .updated(let changes?) where !changes.isEmpty: return changes.map { plain(describe($0, currency: currency, locale: locale)) }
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
    case .manualRate(let from, let to):
      let rate = { (manual: ManualRate) in MoneyText.rate(manual.rate, locale: locale) }
      return Self.moved(String(localized: "Rate you entered", table: "Money"), from.map(rate), to.map(rate))
    case .budget(let from, let to): return Self.moved(String(localized: "Budget", table: "Money"), from.map(budgetName), to.map(budgetName))
    case .fromSavings(let from, let to): return Self.moved(String(localized: "From savings", table: "Money"), from.map(amount), to.map(amount))
    case .goal: return Self.moved(String(localized: "Savings goal", table: "Money"), nil, nil)
    }
  }

  func budgetName(_ id: UUID) -> String {
    guard let record = budgets.state.value?.first(where: { $0.id == id }) else {
      return id == HomeBudget.id ? BudgetCopy.home : String(localized: "A budget not on this device", table: "Money")
    }
    return BudgetCopy.name(id: id, stored: record.name)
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

extension MemoirReading {
  fileprivate var isUnreadable: Bool {
    guard case .unreadable = self else { return false }
    return true
  }
}
