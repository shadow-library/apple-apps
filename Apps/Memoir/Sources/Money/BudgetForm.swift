import Foundation
import MemoirCore
import Observation
import ShadowAppShell
import ShadowCore
import ShadowStore

/// What the budget form offers, read when it opens: the account's day, the home and enabled currencies, every live budget's standing, Home stood in
/// for until it is written, and what the closes hold for an edit.
nonisolated struct BudgetFormOptions: Sendable, Equatable {
  let today: LocalDate
  let home: CurrencyCode
  let enabled: [CurrencyCode]
  let standings: BudgetStandings
  let closes: BudgetCloseState
  let expenseDefaults: ExpenseDefaults

  /// Nil before the vault has settings.
  static func load(_ context: MemoirScreenContext) async throws -> BudgetFormOptions? {
    let today = try await context.today().date
    let now = context.clock.now()
    return try await context.stores.main.read { transaction in
      let book = try BudgetBook.load(from: transaction)
      guard let settings = book.settings, let standings = try BudgetStandings.make(book, today: today) else { return nil }
      return BudgetFormOptions(
        today: today, home: settings.defaultCurrency, enabled: settings.enabledCurrencies, standings: standings,
        closes: try BudgetCloseReads.state(book, today: today, now: now),
        expenseDefaults: ExpenseDefaults(home: settings.defaultCurrency, budgets: book.assignments.budgets, expenses: book.assignments.expenses))
    }
  }

  var budgets: [LiveBudget] { standings.budgets.map(\.budget) }
}

/// Creates a monthly or trip budget, or edits one: its name, limit, trip dates, the owner's one-off threshold and, for a monthly budget, whether its limit
/// shrinks for the days on a trip. Home keeps its name, currency and kind;
/// a saved budget keeps its currency and kind. Writes go only through `BudgetEdits`, which stages and refuses as the plan says; the form tells the owner
/// beforehand what a change will do.
@MainActor
@Observable
final class BudgetForm {
  enum Kind: String, CaseIterable, Hashable {
    case monthly
    case trip
  }

  /// `limitNote` with which of its cases it is.
  struct LimitNote: Equatable {
    enum Kind: Equatable {
      case staged
      case applied
      case appliedDropping
      case refused
    }

    let kind: Kind
    let text: String
  }

  let options: BudgetFormOptions
  let editing: LiveBudget?
  let format: AmountFormat
  let locale: Locale
  var kind: Kind {
    didSet { if !currencies.contains(currency), let first = currencies.first { currency = first } }
  }
  var name: String
  private(set) var currency: CurrencyCode
  var limitText: String
  var from: LocalDate
  var through: LocalDate
  var oneOffText: String
  var reducesForTrips: Bool
  private(set) var isSaving = false
  private(set) var failure: PresentedError?
  @ObservationIgnored private let opening: BudgetDraft?
  @ObservationIgnored private let context: MemoirScreenContext

  /// `plansTrip` starts a new budget as a trip from tomorrow, in a currency away from the usual one (`TripPlanning`).
  init(editing budget: LiveBudget? = nil, plansTrip: Bool = false, options: BudgetFormOptions, context: MemoirScreenContext, locale: Locale) {
    self.options = options
    editing = budget
    self.context = context
    self.locale = locale
    let format = AmountFormat(locale: locale)
    self.format = format
    guard let budget else {
      opening = nil
      kind = .trip
      name = ""
      currency = options.home
      limitText = ""
      from = options.today
      through = options.today.adding(days: 6) ?? options.today
      oneOffText = ""
      reducesForTrips = false
      guard plansTrip, let dates = TripPlanning.defaultDates(today: options.today) else { return }
      from = dates.start
      through = dates.end
      currency = TripPlanning.currency(options.expenseDefaults, today: options.today, offered: currencies)
      return
    }
    let draft = BudgetDraft(budget, on: options.today)
    opening = draft
    name = draft.name ?? ""
    currency = draft.currency
    limitText = draft.limitMinor.map { MoneyText.editable($0, draft.currency, format: format) } ?? ""
    oneOffText = draft.oneOffFromMinor.map { MoneyText.editable($0, draft.currency, format: format) } ?? ""
    reducesForTrips = draft.reducesForTrips
    switch draft.period {
    case .monthly:
      kind = .monthly
      from = options.today
      through = options.today
    case .trip(let start, let end):
      kind = .trip
      from = start
      through = end
    }
  }

  var today: LocalDate { options.today }
  var isEditing: Bool { editing != nil }
  var isHome: Bool { editing?.isHome == true }

  /// The kind and currency are chosen once, when the budget is made.
  var canChangeKindAndCurrency: Bool { editing == nil }

  /// A trip that has started keeps its first day.
  var isStartFixed: Bool {
    guard case .trip(let start, _)? = editing?.record.period else { return false }
    return today >= start
  }

  /// A trip may start at most `BudgetEdits.tripBackdatingDays` before today; nil once its start is fixed.
  var earliestStart: LocalDate? {
    isStartFixed ? nil : today.adding(days: -BudgetEdits.tripBackdatingDays)
  }

  /// The enabled currencies, home first; a monthly budget only in one that has none yet, Home's included.
  var currencies: [CurrencyCode] {
    guard canChangeKindAndCurrency else { return [currency] }
    let enabled = [options.home] + options.enabled.filter { $0 != options.home }
    guard kind == .monthly else { return enabled }
    let taken = Set(options.budgets.filter { $0.record.period == .monthly }.map(\.currency))
    return enabled.filter { !taken.contains($0) }
  }

  /// Every enabled currency already has a monthly budget.
  var isMonthlyUnavailable: Bool { canChangeKindAndCurrency && kind == .monthly && currencies.isEmpty }

  func select(_ currency: CurrencyCode) {
    guard canChangeKindAndCurrency, currencies.contains(currency) else { return }
    self.currency = currency
  }

  var trimmedName: String { name.trimmingCharacters(in: .whitespacesAndNewlines) }

  var nameIssue: String? {
    guard !isHome, !name.isEmpty, trimmedName.isEmpty else { return nil }
    return String(localized: "Enter a name", table: "Money")
  }

  var limit: Result<Int64, AmountInputRefusal> {
    Self.amount(limitText, currency: currency, format: format)
  }

  var limitIssue: String? {
    guard !limitText.trimmingCharacters(in: .whitespaces).isEmpty, case .failure(let refusal) = limit else { return nil }
    return MoneyLabels.amountIssue(refusal, currency: currency, format: format, locale: locale)
  }

  /// Empty is the automatic threshold.
  var oneOff: Result<Int64?, AmountInputRefusal> {
    guard !oneOffText.trimmingCharacters(in: .whitespaces).isEmpty else { return .success(nil) }
    return Self.amount(oneOffText, currency: currency, format: format).map(Optional.some)
  }

  var oneOffIssue: String? {
    guard case .failure(let refusal) = oneOff else { return nil }
    return MoneyLabels.amountIssue(refusal, currency: currency, format: format, locale: locale)
  }

  var period: BudgetPeriodKind {
    kind == .monthly ? .monthly : .trip(from: from, through: through)
  }

  var datesIssue: String? {
    guard kind == .trip else { return nil }
    if through < from { return String(localized: "A trip ends on or after the day it starts.", table: "Money") }
    if let issue = tripDaysIssue(datesRefusal) { return issue }
    if let other = overlappingTrip {
      return String(localized: "This trip shares a day with \(BudgetCopy.name(of: other)). Change the dates so they don’t overlap.", table: "Money")
    }
    guard let earliest = earliestStart, from < earliest, startMoved else { return nil }
    return String(localized: "A trip can start on \(MoneyDates.text(earliest, locale: locale)) at the earliest.", table: "Money")
  }

  /// Why the trip's dates cannot move as typed, as `BudgetEdits` refuses: a closed period, or a month a budget reducing for trips still waits to close.
  var datesRefusal: FinanceError? {
    guard kind == .trip else { return nil }
    do throws(FinanceError) {
      guard let editing, var moved = opening else {
        try BudgetEdits.checkTripDays(from: nil, to: period, closes: options.closes)
        return nil
      }
      guard moved.period != period else { return nil }
      moved.period = period
      _ = try BudgetEdits.preview(moved, of: editing, today: today, closes: options.closes)
      return nil
    } catch {
      return error
    }
  }

  /// Why the trip cannot be deleted: it would give back days of a month a budget reducing for trips has closed or still waits to close.
  var deleteNote: String? {
    guard let editing, case .trip = editing.record.period else { return nil }
    do throws(FinanceError) {
      try BudgetEdits.previewDelete(editing, closes: options.closes)
      return nil
    } catch {
      return tripDaysIssue(error)
    }
  }

  private func tripDaysIssue(_ error: FinanceError?) -> String? {
    switch error {
    case .tripDaysClosed(let start)?:
      if let editing, options.closes.settled.contains(MoneyCloseKey(budget: editing.id, periodStart: start)) {
        return String(localized: "The trip has closed, so its last day stays as it was.", table: "Money")
      }
      return String(
        localized: "\(MoneyDates.month(start, locale: locale)) has already closed, so the trip can’t take in or give back its days.", table: "Money")
    case .limitFixedUntilClosed(let start)?:
      return String(
        localized: "\(MoneyDates.month(start, locale: locale)) hasn’t closed yet, so the trip can’t take in or give back its days until it has.", table: "Money")
    default:
      return nil
    }
  }

  /// The first other trip sharing a day with the dates, as `BudgetEdits` refuses on save; an edit that leaves the dates as saved is not asked again.
  var overlappingTrip: LiveBudget? {
    guard kind == .trip, from <= through, opening == nil || period != opening?.period else { return nil }
    return options.budgets.first { other in
      guard other.id != editing?.id, case .trip(let otherFrom, let otherThrough) = other.record.period else { return false }
      return from <= otherThrough && otherFrom <= through
    }
  }

  /// The limit the last trip in the currency suggests for a new trip's dates; nil while editing, for a monthly budget, or without an earlier trip.
  var suggestion: TripLimitSuggestion? {
    guard editing == nil, kind == .trip else { return nil }
    return TripPlanning.suggestion(options.standings, currency: currency, from: from, through: through)
  }

  /// The suggestion while the limit typed is not already it.
  var offeredSuggestion: TripLimitSuggestion? {
    guard let suggestion, limit != .success(suggestion.limitMinor) else { return nil }
    return suggestion
  }

  func useSuggestion() {
    guard let suggestion = offeredSuggestion else { return }
    limitText = MoneyText.editable(suggestion.limitMinor, suggestion.currency, format: format)
  }

  /// What `BudgetEdits` would write for the draft, or its refusal; nil for a new budget, an amount that does not read, or a draft that moves nothing.
  var preview: Result<BudgetEditPreview, FinanceError>? {
    guard let editing, let draft else { return nil }
    do throws(FinanceError) {
      return try BudgetEdits.preview(draft, of: editing, today: today, closes: options.closes).map { Result<BudgetEditPreview, FinanceError>.success($0) }
    } catch {
      return .failure(error)
    }
  }

  var refusal: FinanceError? {
    guard case .failure(let error)? = preview else { return nil }
    return error
  }

  /// `preview` with the reduction for trips left as saved, so the notes on the limit and the threshold speak only of them.
  private var amountsPreview: Result<BudgetEditPreview, FinanceError>? {
    guard let editing, var draft, let opening else { return nil }
    draft.reducesForTrips = opening.reducesForTrips
    do throws(FinanceError) {
      return try BudgetEdits.preview(draft, of: editing, today: today, closes: options.closes).map { Result<BudgetEditPreview, FinanceError>.success($0) }
    } catch {
      return .failure(error)
    }
  }

  private var amountsRefusal: FinanceError? {
    guard case .failure(let error)? = amountsPreview else { return nil }
    return error
  }

  var limitChange: BudgetStagedChange? {
    guard case .success(let preview)? = amountsPreview else { return nil }
    return preview.limit
  }

  var thresholdChange: BudgetStagedChange? {
    guard case .success(let preview)? = amountsPreview else { return nil }
    return preview.oneOff
  }

  /// Only a monthly budget's limit shrinks for the days on a trip.
  var offersTripReduction: Bool { kind == .monthly }

  /// Why the reduction for trips cannot be turned on or off yet: an ended month with days on a trip still waits to close against the limit it had.
  var reductionNote: String? {
    guard let editing, let opening, offersTripReduction, reducesForTrips != opening.reducesForTrips else { return nil }
    var toggled = opening
    toggled.reducesForTrips = reducesForTrips
    do throws(FinanceError) {
      _ = try BudgetEdits.preview(toggled, of: editing, today: today, closes: options.closes)
      return nil
    } catch {
      guard case .limitFixedUntilClosed(let start) = error else { return nil }
      return String(
        localized: "\(MoneyDates.month(start, locale: locale)) hasn’t closed yet and is judged against the limit it had. Change this once it has closed.",
        table: "Money")
    }
  }

  /// How this month's limit is reduced for the days on a trip, as the saved budget has it; nil while nothing reduces it.
  var reductionCaption: String? {
    guard let editing, let limit = options.standings.standing(of: editing.id)?.limit else { return nil }
    return BudgetCopy.reduction(limit, currency: currency, locale: locale)
  }

  /// What saving the limit will do, or why it cannot be saved; nil when the limit does not move.
  var limitNote: String? { limitNoteEntry?.text }

  var limitNoteEntry: LimitNote? {
    let money = { (minor: Int64) in MoneyText.formatted(minor, self.currency, locale: self.locale) }
    switch datesRefusal == nil ? amountsRefusal : nil {
    case .limitChangedThisMonth?:
      guard let opening = openingLimitMinor else {
        return LimitNote(kind: .refused, text: String(localized: "This month’s limit has already changed. Raise it again next month.", table: "Money"))
      }
      return LimitNote(
        kind: .refused,
        text: String(localized: "This month’s limit has already changed, so until next month it can go up only as far as \(money(opening)).", table: "Money"))
    case .tripLimitLocked?:
      return LimitNote(kind: .refused, text: String(localized: "The trip has started, so its limit can only go down.", table: "Money"))
    case .limitFixedUntilClosed(let start)?:
      guard kind == .monthly else {
        return LimitNote(
          kind: .refused, text: String(localized: "The trip has ended but hasn’t closed yet, so its limit stays as it was until it closes.", table: "Money"))
      }
      return LimitNote(
        kind: .refused,
        text: String(
          localized: "\(MoneyDates.month(start, locale: locale)) hasn’t closed yet and is judged against the limit it had. Change the limit once it has closed.",
          table: "Money"))
    default:
      break
    }
    switch limitChange {
    case nil:
      return nil
    case .applies(let dropping)?:
      let applies =
        kind == .trip
        ? String(localized: "The new limit counts for the whole trip.", table: "Money")
        : String(localized: "The new limit counts for the whole of this month.", table: "Money")
      guard let dropping else { return LimitNote(kind: .applied, text: applies) }
      let dropped = String(
        localized: "The change to \(money(dropping.amountMinor)) planned for \(MoneyDates.text(dropping.from, locale: locale)) is dropped.", table: "Money")
      return LimitNote(kind: .appliedDropping, text: [applies, dropped].joined(separator: " "))
    case .staged(let staged, let keeping)?:
      let day = MoneyDates.text(staged.from, locale: locale)
      guard let keeping else { return LimitNote(kind: .staged, text: String(localized: "The new limit starts on \(day).", table: "Money")) }
      return LimitNote(
        kind: .staged,
        text: String(localized: "A raise waits for next month: the new limit starts on \(day), and this month keeps \(money(keeping)).", table: "Money"))
    }
  }

  var thresholdNote: String? {
    guard case .staged(let staged, _)? = thresholdChange else { return nil }
    return String(
      localized: "This threshold starts on \(MoneyDates.text(staged.from, locale: locale)), since a lower one waits for the next month.", table: "Money")
  }

  /// The limit the month opened with, which a raise this month may go back up to.
  private var openingLimitMinor: Int64? {
    guard let editing, let lastMonth = DateSpan.month(of: today)?.start.adding(days: -1) else { return nil }
    return editing.limitMinor(on: lastMonth)
  }

  /// The threshold the budget uses while the field is empty: the owner's, or the automatic one this month.
  var currentThreshold: String? {
    guard let editing, let minor = options.standings.standing(of: editing.id)?.oneOff.minor else { return nil }
    return MoneyText.formatted(minor, currency, locale: locale)
  }

  var draft: BudgetDraft? {
    guard case .success(let limit) = limit, case .success(let oneOff) = oneOff else { return nil }
    let reduces = offersTripReduction && reducesForTrips
    guard let opening else {
      return BudgetDraft(name: trimmedName, currency: currency, limitMinor: limit, period: period, oneOffFromMinor: oneOff, reducesForTrips: reduces)
    }
    var draft = opening
    draft.limitMinor = limit
    draft.oneOffFromMinor = oneOff
    draft.reducesForTrips = reduces
    guard !isHome else { return draft }
    draft.name = trimmedName
    draft.period = period
    return draft
  }

  var hasChanges: Bool {
    guard let opening else { return !name.isEmpty || !limitText.isEmpty || !oneOffText.isEmpty || reducesForTrips }
    return draft.map { $0 != opening } ?? true
  }

  var canSave: Bool {
    guard !isSaving, draft != nil, datesIssue == nil, !isMonthlyUnavailable, refusal == nil else { return false }
    guard isHome || !trimmedName.isEmpty else { return false }
    return !isEditing || hasChanges
  }

  /// The budget's id once written; nil when nothing was written, with the failure shown.
  func save() async -> UUID? {
    guard canSave, let draft else { return nil }
    isSaving = true
    failure = nil
    defer { isSaving = false }
    do {
      let today = try await context.today().date
      if let editing, let opening {
        let id = editing.id
        try await context.writer.write { _, transaction in
          _ = try BudgetEdits.update(id, today: today, in: &transaction) { Self.apply(draft, changedFrom: opening, to: &$0) }
        }
        return id
      }
      let id = UUID.v7(at: context.clock.now())
      try await context.writer.write { _, transaction in
        _ = try BudgetEdits.create(draft, id: id, today: today, in: &transaction)
      }
      return id
    } catch {
      let budgets = options.budgets
      failure = WritingErrors.presented(error) { id in budgets.first { $0.id == id }.map(BudgetCopy.name(of:)) }
      return nil
    }
  }

  /// Every budget but Home can be deleted; its expenses count by the assignment rule again.
  func delete() async -> Bool {
    guard let editing, !editing.isHome, !isSaving, deleteNote == nil else { return false }
    isSaving = true
    failure = nil
    defer { isSaving = false }
    let id = editing.id
    do {
      let today = try await context.today().date
      try await context.writer.write { _, transaction in try BudgetEdits.delete(id, today: today, in: &transaction) }
      return true
    } catch {
      failure = WritingErrors.presented(error)
      return false
    }
  }

  func edited() {
    failure = nil
  }

  /// Only the fields the owner moved, so a change written elsewhere while the form was open stays.
  private nonisolated static func apply(_ draft: BudgetDraft, changedFrom opening: BudgetDraft, to current: inout BudgetDraft) {
    if draft.name != opening.name { current.name = draft.name }
    if draft.period != opening.period { current.period = draft.period }
    if draft.limitMinor != opening.limitMinor { current.limitMinor = draft.limitMinor }
    if draft.oneOffFromMinor != opening.oneOffFromMinor { current.oneOffFromMinor = draft.oneOffFromMinor }
    if draft.reducesForTrips != opening.reducesForTrips { current.reducesForTrips = draft.reducesForTrips }
  }

  private var startMoved: Bool {
    guard case .trip(let start, _)? = editing?.record.period else { return true }
    return from != start
  }

  private static func amount(_ text: String, currency: CurrencyCode, format: AmountFormat) -> Result<Int64, AmountInputRefusal> {
    do throws(AmountInputRefusal) {
      return .success(try AmountInput.boundedMinorUnits(text, currency: currency, format: format, allowsZero: true))
    } catch {
      return .failure(error)
    }
  }
}
