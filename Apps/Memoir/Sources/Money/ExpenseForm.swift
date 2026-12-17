import Foundation
import MemoirCore
import Observation
import ShadowAppShell
import ShadowCore
import ShadowStore

@MainActor
@Observable
final class ExpenseForm {
  enum Mode: Equatable {
    case create
    case prefilled(ExpensePrefill)
    case edit(ExpenseRecord)
  }

  let mode: Mode
  let options: MoneyOptions
  let format: AmountFormat
  let locale: Locale
  var amountText: String
  /// Empty for the reference rate; the home currency per one unit of the expense's currency otherwise.
  var rateText: String
  private(set) var currency: CurrencyCode
  var category: CategoryKey
  /// A new expense's currency follows its date (`MoneyOptions.defaultCurrency`) until the owner picks one.
  var occurredOn: LocalDate {
    didSet {
      guard occurredOn != oldValue, original == nil, !currencyChosen else { return }
      take(options.defaultCurrency(on: occurredOn))
    }
  }
  var note: String
  var merchant: String
  /// Nil before the vault has settings.
  var budget: BudgetPick?
  /// Empty for nothing from savings; the part paid from savings in the expense's currency otherwise.
  var fromSavingsText: String
  var goal: UUID?
  private(set) var isSaving = false
  private(set) var failure: PresentedError?
  /// The receipt being added with a new expense; nil when editing, since a saved expense's receipt is fixed.
  let receipt: ReceiptDraft?
  @ObservationIgnored private let writer: MemoirWriter
  @ObservationIgnored private let stores: MemoirStores
  @ObservationIgnored private let original: ExpenseRecord?
  @ObservationIgnored private let originalRateText: String
  @ObservationIgnored private let opening: Opening
  @ObservationIgnored private let bankMessage: BankMessageExpense?
  @ObservationIgnored private let context: MemoirScreenContext
  @ObservationIgnored private var currencyChosen = false

  init(
    mode: Mode, options: MoneyOptions, context: MemoirScreenContext, locale: Locale, receipt: ReceiptDraft? = nil, bankMessage: BankMessageExpense? = nil
  ) {
    self.mode = mode
    self.options = options
    self.bankMessage = bankMessage
    self.context = context
    writer = context.writer
    stores = context.stores
    format = AmountFormat(locale: locale)
    self.locale = locale
    switch mode {
    case .create, .prefilled:
      let prefill = mode.prefill
      let start = prefill.map { Opening($0, format: AmountFormat(locale: locale)) } ?? Opening()
      original = nil
      self.receipt = receipt
      opening = start
      currencyChosen = prefill != nil
      amountText = start.amountText
      rateText = ""
      originalRateText = ""
      currency = prefill?.currency ?? options.defaultCurrency(on: options.deviceToday)
      category = prefill?.category ?? MoneyBook.uncategorised ?? MoneyBook.builtInCategories[0]
      occurredOn = bankMessage?.occurredOn ?? options.deviceToday
      note = start.note
      merchant = start.merchant
      budget = BudgetPick(budgets: options.budgets, stored: nil, spending: .expense)
      fromSavingsText = ""
      goal = nil
    case .edit(let expense):
      original = expense
      self.receipt = nil
      opening = Opening()
      amountText = MoneyText.editable(expense.amountMinor, expense.currency, format: format)
      let manual = expense.manualRate.flatMap { $0.quote == options.home ? $0.rate : nil }
      let shownRate = manual.map { MoneyText.editableRate($0, format: AmountFormat(locale: locale)) } ?? ""
      rateText = shownRate
      originalRateText = shownRate
      currency = expense.currency
      category = expense.category
      occurredOn = expense.occurredOn
      note = expense.note ?? ""
      merchant = expense.merchant ?? ""
      let spending = BudgetAssignment.Spending(expense, subscriptionOverride: Self.subscriptionOverride(of: expense, options: options))
      budget = BudgetPick(budgets: options.budgets, stored: expense.budget, spending: spending)
      let editableFormat = AmountFormat(locale: locale)
      fromSavingsText = expense.fromSavingsMinor.map { MoneyText.editable($0, expense.currency, format: editableFormat) } ?? ""
      goal = expense.goal
    }
  }

  /// A confirmed cycle's expense counts where its subscription's override says unless it has one of its own.
  var subscriptionOverride: UUID? { Self.subscriptionOverride(of: original, options: options) }

  private static func subscriptionOverride(of expense: ExpenseRecord?, options: MoneyOptions) -> UUID? {
    expense?.cycle.flatMap { options.subscriptionBudgets[$0.subscription] }
  }

  var isEditing: Bool { original != nil }

  var refundNote: String? {
    guard let original, let refundedMinor = options.refundedMinor[original.id], refundedMinor > 0 else { return nil }
    return String(localized: "\(MoneyText.formatted(refundedMinor, currency, locale: locale)) of this expense was refunded. The amount is what remains.", table: "Money")
  }

  var canChangeCurrency: Bool { original == nil }

  var currencies: [CurrencyCode] { options.currencies(including: currency) }

  /// The owner's own choice, which a later change of the date keeps.
  func select(_ currency: CurrencyCode) {
    guard canChangeCurrency else { return }
    currencyChosen = true
    take(currency)
  }

  private func take(_ currency: CurrencyCode) {
    guard currency != self.currency else { return }
    self.currency = currency
    rateText = ""
  }

  /// The live categories with the one the expense holds, even archived or one this vault does not know, so opening and saving never drops it.
  var categories: [CategoryKey] {
    let offered = options.categories(including: category).map(\.key)
    return offered.contains(category) ? offered : [category] + offered
  }

  func fill(_ prefill: ExpensePrefill) {
    guard original == nil else { return }
    let start = Opening(prefill, format: format)
    currencyChosen = true
    take(prefill.currency)
    amountText = start.amountText
    category = prefill.category
    note = start.note
    merchant = start.merchant
  }

  var latestDate: LocalDate { max(options.today, options.deviceToday, original?.occurredOn ?? options.today) }

  var amount: Result<Int64, AmountInputRefusal> {
    do throws(AmountInputRefusal) {
      return .success(try AmountInput.boundedMinorUnits(amountText, currency: currency, format: format, allowsZero: original?.amountMinor == 0))
    } catch {
      return .failure(error)
    }
  }

  /// The expense counts in a budget that keeps another currency.
  var countsInAnotherCurrency: Bool {
    guard let home = options.home else { return false }
    return currency != (assignedBudget?.currency ?? home)
  }

  /// The expense needs a rate, for its budget or for a draw on savings kept in home, so the owner may give one.
  var offersRate: Bool {
    if countsInAnotherCurrency { return true }
    guard let home = options.home, currency != home, case .success(let draw?) = fromSavings else { return false }
    return draw > 0
  }

  /// No rate typed is the reference rate; a typed one converts this expense alone. Until the field is edited, a saved expense keeps its own, even one
  /// into another currency than home, which the field cannot show.
  var manualRate: Result<ManualRate?, RateInputRefusal> {
    guard rateText != originalRateText, offersRate, let home = options.home else { return .success(original?.manualRate) }
    guard !rateText.trimmingCharacters(in: .whitespaces).isEmpty else { return .success(nil) }
    do throws(RateInputRefusal) {
      return .success(ManualRate(rate: try RateInput.rate(rateText, format: format).text, quote: home))
    } catch {
      return .failure(error)
    }
  }

  var rateIssue: String? {
    guard case .failure(let refusal) = manualRate else { return nil }
    return MoneyLabels.rateIssue(refusal, format: format)
  }

  var amountIssue: String? {
    guard !amountText.trimmingCharacters(in: .whitespaces).isEmpty, case .failure(let refusal) = amount else { return nil }
    return MoneyLabels.amountIssue(refusal, currency: currency, format: format, locale: locale)
  }

  var hasChanges: Bool {
    guard let original else {
      return amountText != opening.amountText || !rateText.isEmpty || note != opening.note || merchant != opening.merchant || receipt?.hasPhoto == true
        || budget?.override != nil || !fromSavingsText.isEmpty || goal != nil
    }
    return edited(original).map { $0 != original } ?? true
  }

  /// Why a saved expense cannot move where its date or budget now say: into another budget period that has closed, as `ExpenseEdits` refuses (D1).
  var periodIssue: String? {
    guard let original, let edited = edited(original) else { return nil }
    do throws(FinanceError) {
      try ExpenseEdits.checkPeriod(
        of: edited, replacing: original, subscriptionOverride: subscriptionOverride, budgets: options.budgets, settled: options.settledPeriods)
      return nil
    } catch {
      guard case .periodClosed(let start) = error else { return nil }
      if let trip = assignedBudget, trip.record.period != .monthly {
        return String(localized: "\(BudgetCopy.name(of: trip)) has already closed, so the expense can’t move into it.", table: "Money")
      }
      return String(localized: "\(MoneyDates.month(start, locale: locale)) has already closed, so the expense can’t move into it.", table: "Money")
    }
  }

  var canSave: Bool {
    guard !isSaving, case .success = amount, case .success = manualRate, case .success = fromSavings, occurredOn <= latestDate, receipt?.blocksSave != true,
      periodIssue == nil
    else { return false }
    return original == nil || hasChanges
  }

  func preview(locale: Locale) -> String? {
    guard case .success(let minor) = amount else { return nil }
    let typed = MoneyText.formatted(minor, currency, locale: locale)
    guard let home = options.home, countsInAnotherCurrency else { return String(localized: "\(typed) will be saved.", table: "Money") }
    let budget = assignedBudget.map(BudgetCopy.name(of:)) ?? BudgetCopy.home
    let counted = assignedBudget?.currency ?? home
    if case .success(let manual?) = manualRate, let exchange = try? ExchangeRate(manual.rate),
      let converted = try? HomeConversion.convert(MoneyAmount(amountMinor: minor, currency: currency), to: home, at: exchange)
    {
      let estimate = MoneyText.formatted(converted, locale: locale)
      return String(localized: "\(typed) ≈ \(estimate) at \(MoneyText.rate(manual.rate, locale: locale)), the rate you entered.", table: "Money")
    }
    if let rate = original?.rate, rate.quote == home, let exchange = try? ExchangeRate(rate.rate),
      let converted = try? HomeConversion.convert(MoneyAmount(amountMinor: minor, currency: currency), to: home, at: exchange)
    {
      let estimate = MoneyText.formatted(converted, locale: locale)
      let rateText = MoneyText.rate(rate.rate, locale: locale)
      return String(localized: "\(typed) ≈ \(estimate) at \(rateText), the rate this expense is locked to.", table: "Money")
    }
    let day = MoneyDates.text(occurredOn, locale: locale, showsYear: false)
    return String(localized: "\(typed) counts in \(budget) in \(counted.code) at the rate on \(day), once it’s published.", table: "Money")
  }

  var fromSavings: Result<Int64?, AmountInputRefusal> {
    guard !fromSavingsText.trimmingCharacters(in: .whitespaces).isEmpty else { return .success(nil) }
    do throws(AmountInputRefusal) {
      return .success(try AmountInput.boundedMinorUnits(fromSavingsText, currency: currency, format: format, allowsZero: true))
    } catch {
      return .failure(error)
    }
  }

  var fromSavingsIssue: String? {
    guard case .failure(let refusal) = fromSavings else { return nil }
    return MoneyLabels.amountIssue(refusal, currency: currency, format: format, locale: locale)
  }

  /// The active goals, and the one the expense already names when it no longer fills, so opening and saving never drops it.
  var goalChoices: [GoalChoice] {
    guard let savings = options.savings else { return [] }
    var choices = savings.activeGoals.map { GoalChoice(id: $0.id, name: $0.name) }
    if let stored = original?.goal, !choices.contains(where: { $0.id == stored }) {
      let name = savings.goal(stored).map { String(localized: "\($0.name) (no longer filling)", table: "Money") }
      choices.append(GoalChoice(id: stored, name: name ?? String(localized: "A deleted goal", table: "Money")))
    }
    return choices
  }

  /// The budget the expense counts in, as the chip assigns it, whose one-off threshold a draw that buys no goal must reach.
  var assignedBudget: LiveBudget? {
    guard let budget else { return nil }
    let id = budget.assignment(currency: currency, on: occurredOn).budget
    return options.budgets.budget(id) ?? (id == HomeBudget.id ? options.budgets.home : nil)
  }

  /// The currencies a refusal of the draw counts in: the budget's for the one-off threshold, home for what is available.
  var savingsAmounts: SavingsAmounts? {
    guard let home = options.savings?.home else { return nil }
    return SavingsAmounts(budget: assignedBudget?.currency ?? home, home: home)
  }

  /// What the core holds a draw on savings to, said before saving: a goal's purchase needs no one-off but waits out the cooling-off, any other draw is a
  /// one-off of the budget's threshold; what is available; and that a draw in a currency without a rate waits for it.
  func savingsNotes(locale: Locale) -> [String] {
    savingsNoteEntries(locale: locale).map(\.text)
  }

  func savingsNoteEntries(locale: Locale) -> [SavingsNote] {
    guard let savings = options.savings else { return [] }
    var notes = [SavingsNote]()
    if goal != nil {
      notes.append(
        SavingsNote(
          .goal,
          String(
            localized: "Buying a goal needn’t be a one-off. A goal can be bought from \(SavingsRules.coolingOffDays) days after it was made.", table: "Money")))
    } else if let budget = assignedBudget {
      let name = BudgetCopy.name(of: budget)
      if let threshold = savings.oneOffThreshold(of: budget, on: occurredOn).minor {
        let amount = MoneyText.formatted(threshold, budget.currency, locale: locale)
        notes.append(SavingsNote(.oneOff, String(localized: "Only a one-off can be paid from savings: in \(name), \(amount) or more.", table: "Money")))
      } else {
        notes.append(
          SavingsNote(.noOneOff, String(localized: "\(name) has no one-off amount yet, so only a goal’s purchase can be paid from savings.", table: "Money")))
      }
    }
    let available = SavingsCopy.available(savings.overview.balance, locale: locale)
    notes.append(
      SavingsNote(
        .available,
        (original?.fromSavingsMinor ?? 0) > 0
          ? String(localized: "\(available), besides what this expense already draws.", table: "Money") : available))
    if currency != savings.home, case .success(nil) = manualRate, original?.rate == nil {
      notes.append(
        SavingsNote(
          .needsRate,
          String(localized: "A part from savings in \(currency.code) needs a rate: one you enter, or the day’s reference rate once it’s known.", table: "Money")))
    }
    return notes
  }

  func edited() {
    failure = nil
  }

  /// The expense's id once written; `nil` when the amount does not read or the write failed, with the failure shown.
  func save() async -> UUID? {
    guard canSave, case .success(let minor) = amount, case .success(let manualRate) = manualRate, case .success(let fromSavings) = fromSavings else {
      return nil
    }
    if bankMessage != nil, !BankMessagePilot.isEnabled(in: context) {
      failure = PresentedError(headline: String(localized: "Bank message import is turned off.", table: "Money"), detail: nil)
      return nil
    }
    isSaving = true
    failure = nil
    defer { isSaving = false }
    do {
      let moved = budget?.movedOverride
      if let original {
        let id = original.id
        let fields = fields(minor: minor, manualRate: manualRate, fromSavings: fromSavings, budget: budget.map(\.written) ?? original.budget)
        _ = try await writer.write { issuer, transaction in
          try BudgetPick.requireLive(moved, in: transaction)
          return try ExpenseEdits.update(id, issuer: issuer, in: &transaction) { expense in fields.apply(to: &expense) }
        }
        return id
      }
      let now = writer.clock.now()
      let expense = ExpenseRecord(
        id: bankMessage?.referencedID ?? UUID.v7(at: now), amountMinor: minor, currency: currency, occurredOn: occurredOn, category: category,
        merchant: Self.text(merchant), note: Self.text(note),
        manualRate: manualRate, budget: budget?.override, fromSavingsMinor: fromSavings, goal: goal, loggedAtMillis: MemoirClock.millis(now),
        loggedZone: writer.clock.deviceZone().identifier)
      if bankMessage?.referencedID != nil {
        let saved = try await writer.write { issuer, transaction in
          try BudgetPick.requireLive(moved, in: transaction)
          return try ExpenseEdits.createIfAbsent(expense, issuer: issuer, in: &transaction)
        }
        if saved == nil {
          failure = PresentedError(headline: String(localized: "This bank transaction has already been imported.", table: "Money"), detail: nil)
        }
        return saved
      }
      guard let receipt else {
        return try await writer.write { issuer, transaction in
          try BudgetPick.requireLive(moved, in: transaction)
          return try ExpenseEdits.create(expense, issuer: issuer, in: &transaction).expense.id
        }
      }
      do throws(ReceiptWriteError) {
        return try await ReceiptWrites.create(expense, attaching: receipt.attachment, requiringLive: moved, blobs: receipt.blobs, writer: writer).id
      } catch .blob(let error) {
        failure = ReceiptCopy.photoNotKept(error)
        return nil
      } catch .write(let error) {
        throw error
      }
    } catch {
      failure = WritingErrors.presented(error, savings: savingsAmounts)
      if BudgetPick.isAbsentBudget(error), let budgets = try? await MoneyOptions.budgets(in: stores) { budget?.refresh(budgets) }
      return nil
    }
  }

  private func edited(_ expense: ExpenseRecord) -> ExpenseRecord? {
    guard case .success(let minor) = amount, case .success(let manualRate) = manualRate, case .success(let fromSavings) = fromSavings else { return nil }
    var edited = expense
    fields(minor: minor, manualRate: manualRate, fromSavings: fromSavings, budget: budget.map(\.written) ?? expense.budget).apply(to: &edited)
    return edited
  }

  private func fields(minor: Int64, manualRate: ManualRate?, fromSavings: Int64?, budget: UUID?) -> Fields {
    Fields(
      minor: minor, category: category, occurredOn: occurredOn, note: Self.text(note), merchant: Self.text(merchant), manualRate: manualRate, budget: budget,
      fromSavings: fromSavings, goal: goal)
  }

  private static func text(_ value: String) -> String? {
    let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
    return trimmed.isEmpty ? nil : trimmed
  }

  /// What a new expense opens with, against which leaving it counts as discarding changes.
  private nonisolated struct Opening {
    var amountText = ""
    var note = ""
    var merchant = ""

    init() {}

    init(_ prefill: ExpensePrefill, format: AmountFormat) {
      amountText = prefill.amountMinor.map { MoneyText.editable($0, prefill.currency, format: format) } ?? ""
      note = prefill.note ?? ""
      merchant = prefill.merchant ?? ""
    }
  }

  private nonisolated struct Fields: Sendable {
    let minor: Int64
    let category: CategoryKey
    let occurredOn: LocalDate
    let note: String?
    let merchant: String?
    let manualRate: ManualRate?
    let budget: UUID?
    let fromSavings: Int64?
    let goal: UUID?

    func apply(to expense: inout ExpenseRecord) {
      expense.amountMinor = minor
      expense.category = category
      expense.occurredOn = occurredOn
      expense.note = note
      expense.merchant = merchant
      expense.manualRate = manualRate
      expense.budget = budget
      expense.fromSavingsMinor = fromSavings
      expense.goal = goal
    }
  }
}

extension ExpenseForm.Mode {
  var prefill: ExpensePrefill? {
    guard case .prefilled(let prefill) = self else { return nil }
    return prefill
  }
}
