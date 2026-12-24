import AccrueCore
import Foundation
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
    case buying(SavingsGoalRecord)
    case edit(ExpenseRecord)
  }

  let mode: Mode
  let options: MoneyOptions
  let format: AmountFormat
  let locale: Locale
  var amountText: String
  private(set) var currency: CurrencyCode
  var category: CategoryKey
  /// A new expense's currency follows its date (`MoneyOptions.defaultCurrency`) until the owner picks one.
  var occurredOn: LocalDate {
    didSet {
      guard occurredOn != oldValue, original == nil, !currencyChosen, let usual = options.defaultCurrency(on: occurredOn) else { return }
      currency = usual
    }
  }
  var note: String
  var merchant: String
  var budget: BudgetPick
  /// Empty for nothing from savings; the part paid from savings in the expense's currency otherwise.
  var fromSavingsText: String
  /// The goal the expense buys, set only by opening the form from that goal.
  let goal: UUID?
  private(set) var isSaving = false
  private(set) var failure: PresentedError?
  /// The receipt being added; nil once the expense has one, which is fixed.
  let receipt: ReceiptDraft?
  @ObservationIgnored private let writer: AccrueWriter
  @ObservationIgnored private let store: VaultStore
  @ObservationIgnored private let original: ExpenseRecord?
  @ObservationIgnored private let opening: Opening
  @ObservationIgnored private let bankMessage: BankMessageExpense?
  @ObservationIgnored private let context: AccrueScreenContext
  @ObservationIgnored private var currencyChosen = false

  init(
    mode: Mode, options: MoneyOptions, context: AccrueScreenContext, locale: Locale, receipt: ReceiptDraft? = nil, bankMessage: BankMessageExpense? = nil
  ) {
    self.mode = mode
    self.options = options
    self.bankMessage = bankMessage
    self.context = context
    writer = context.writer
    store = context.store
    format = AmountFormat(locale: locale)
    self.locale = locale
    switch mode {
    case .create, .prefilled, .buying:
      let purchase = mode.goal.map { GoalPurchase($0, share: options.savings.share(of: $0.id)) }
      let prefill = purchase?.prefill ?? mode.prefill
      var start = prefill.map { Opening($0, format: AmountFormat(locale: locale)) } ?? Opening()
      if let purchase, purchase.fromSavingsMinor > 0 {
        start.fromSavingsText = MoneyText.editable(purchase.fromSavingsMinor, purchase.prefill.currency, format: AmountFormat(locale: locale))
      }
      original = nil
      self.receipt = receipt
      opening = start
      currencyChosen = prefill != nil
      amountText = start.amountText
      currency = prefill?.currency ?? options.defaultCurrency(on: options.today) ?? SettingsCurrencies.standard(for: locale)
      category = prefill?.category ?? MoneyBook.uncategorised ?? MoneyBook.builtInCategories[0]
      occurredOn = bankMessage?.occurredOn ?? options.today
      note = start.note
      merchant = start.merchant
      budget = BudgetPick(budgets: options.budgets, stored: nil, spending: .expense)
      fromSavingsText = start.fromSavingsText
      goal = mode.goal?.id
    case .edit(let expense):
      original = expense
      self.receipt = expense.receipt == nil ? receipt : nil
      opening = Opening()
      amountText = MoneyText.editable(expense.amountMinor, expense.currency, format: format)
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

  var canChangeCurrency: Bool { original == nil && goal == nil }

  var currencies: [CurrencyCode] { options.currencies(on: occurredOn, including: currency) }

  /// The owner's own choice, which a later change of the date keeps.
  func select(_ currency: CurrencyCode) {
    guard canChangeCurrency else { return }
    currencyChosen = true
    self.currency = currency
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
    currency = prefill.currency
    amountText = start.amountText
    category = prefill.category
    note = start.note
    merchant = start.merchant
  }

  var latestDate: LocalDate { max(options.today, original?.occurredOn ?? options.today) }

  var amount: Result<Int64, AmountInputRefusal> {
    do throws(AmountInputRefusal) {
      return .success(try AmountInput.boundedMinorUnits(amountText, currency: currency, format: format, allowsZero: original?.amountMinor == 0))
    } catch {
      return .failure(error)
    }
  }

  var amountIssue: String? {
    guard !amountText.trimmingCharacters(in: .whitespaces).isEmpty, case .failure(let refusal) = amount else { return nil }
    return MoneyLabels.amountIssue(refusal, typed: amountText, currency: currency, format: format, locale: locale)
  }

  var hasChanges: Bool {
    guard let original else {
      return amountText != opening.amountText || note != opening.note || merchant != opening.merchant || receipt?.hasPhoto == true
        || budget.override != nil || fromSavingsText != opening.fromSavingsText
    }
    return receipt?.hasPhoto == true || (edited(original).map { $0 != original } ?? true)
  }

  /// Why a saved expense cannot move where its date or budget now say: out of every budget, or into a budget period that has closed, as `ExpenseEdits`
  /// refuses (D1).
  var periodIssue: String? {
    guard let original, let edited = edited(original) else { return nil }
    do throws(FinanceError) {
      try ExpenseEdits.checkPeriod(
        of: edited, replacing: original, subscriptionOverride: subscriptionOverride, budgets: options.budgets, closed: options.closedPeriods)
      return nil
    } catch {
      if case .currencyNotBudgeted = error { return BudgetCopy.missingBudget(currency) }
      guard case .periodClosed(let start) = error else { return nil }
      if let trip = assignedBudget, trip.record.period != .monthly {
        return String(localized: "\(BudgetCopy.name(of: trip)) has already closed, so the expense can’t move into it.", table: "Money")
      }
      return String(localized: "\(MoneyDates.month(start, locale: locale)) has already closed, so the expense can’t move into it.", table: "Money")
    }
  }

  /// Said while the date and budget fall in a period that has closed, whose figures no expense changes any more.
  var closedPeriodNote: String? {
    guard periodIssue == nil else { return nil }
    var placed = original ?? ExpenseRecord(id: UUID(), amountMinor: 0, currency: currency, occurredOn: occurredOn, category: category, loggedAtMillis: 0)
    placed.occurredOn = occurredOn
    placed.budget = original == nil ? budget.override : budget.written
    let closed = ExpenseEdits.closedPeriod(of: placed, subscriptionOverride: subscriptionOverride, budgets: options.budgets, closed: options.closedPeriods)
    guard let closed else { return nil }
    return BudgetCopy.closedPeriod(closed, budget: options.budgets.budget(closed.budget), locale: locale)
  }

  var canSave: Bool {
    guard !isSaving, case .success = amount, case .success = fromSavings, fromSavingsIssue == nil, goalIssue == nil, occurredOn <= latestDate,
      receipt?.blocksSave != true, periodIssue == nil
    else { return false }
    return original == nil ? assignedBudget != nil : hasChanges
  }

  /// Savings in the expense's currency; nil when nothing is kept in it.
  var savingsPot: SavingsPot? { options.savings.overview.pot(in: currency) }

  /// Only a goal's purchase draws on savings; an expense that drew without a goal keeps its part editable.
  var offersSavings: Bool { goal != nil || (original?.fromSavingsMinor ?? 0) > 0 }

  var fromSavings: Result<Int64?, AmountInputRefusal> {
    guard !fromSavingsText.trimmingCharacters(in: .whitespaces).isEmpty else { return .success(nil) }
    do throws(AmountInputRefusal) {
      return .success(try AmountInput.boundedMinorUnits(fromSavingsText, currency: currency, format: format, allowsZero: true))
    } catch {
      return .failure(error)
    }
  }

  var fromSavingsIssue: String? {
    let part: Int64
    switch fromSavings {
    case .failure(let refusal): return MoneyLabels.amountIssue(refusal, typed: fromSavingsText, currency: currency, format: format, locale: locale)
    case .success(nil): return nil
    case .success(let minor?): part = minor
    }
    guard part > 0 else { return String(localized: "Enter an amount above zero, or leave it empty.", table: "Money") }
    if case .success(let minor) = amount, part > minor {
      return String(localized: "The part from savings can’t be more than the expense.", table: "Money")
    }
    let earlier = original?.fromSavingsMinor ?? 0
    guard part > earlier, let pot = savingsPot else { return nil }
    let available = Int64(clamping: Int128(pot.balance.availableMinor) + Int128(earlier))
    guard part > available else { return nil }
    return String(localized: "Your savings can cover up to \(MoneyText.formatted(available, currency, locale: locale)) right now.", table: "Money")
  }

  var goalIssue: String? {
    guard original == nil, let goal, let created = options.savings.goal(goal)?.createdOn, let buyFrom = SavingsRules.buyFrom(createdOn: created),
      min(occurredOn, options.today) < buyFrom
    else { return nil }
    return GoalCopy.buyFrom(buyFrom, locale: locale)
  }

  var goalName: String? {
    goal.map { options.savings.goal($0)?.name ?? String(localized: "A deleted goal", table: "Money") }
  }

  /// The budget the expense counts in, as the chip assigns it.
  var assignedBudget: LiveBudget? {
    budget.assignment(currency: currency, on: occurredOn).flatMap { options.budgets.budget($0.budget) }
  }

  /// What the core holds a draw on savings to, said before saving: a goal's cooling-off, and what is available.
  func savingsNotes(locale: Locale) -> [SavingsNote] {
    guard let pot = savingsPot else { return [] }
    var notes = [SavingsNote]()
    if goal != nil, goalIssue == nil {
      notes.append(SavingsNote(.goal, String(localized: "A goal can be bought from \(SavingsRules.coolingOffDays) days after it was made.", table: "Money")))
    }
    let available = SavingsCopy.available(pot.balance, locale: locale)
    notes.append(
      SavingsNote(
        .available,
        (original?.fromSavingsMinor ?? 0) > 0
          ? String(localized: "\(available), besides what this expense already draws.", table: "Money") : available))
    return notes
  }

  func edited() {
    failure = nil
  }

  /// The expense's id once written; `nil` when the amount does not read or the write failed, with the failure shown.
  func save() async -> UUID? {
    guard canSave, case .success(let minor) = amount, case .success(let fromSavings) = fromSavings else {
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
      let moved = budget.movedOverride
      if let original {
        let id = original.id
        let fields = fields(minor: minor, fromSavings: fromSavings, budget: budget.written)
        if let receipt, let photo = receipt.attachment {
          return try await keepingPhoto { () async throws(ReceiptWriteError) in
            try await ReceiptWrites.update(id, attaching: photo, requiringLive: moved, blobs: receipt.blobs, writer: writer) { fields.apply(to: &$0) }.id
          }
        }
        _ = try await writer.write { moment, transaction in
          try BudgetPick.requireLive(moved, in: transaction)
          return try ExpenseEdits.update(id, at: moment, in: &transaction) { expense in fields.apply(to: &expense) }
        }
        return id
      }
      let now = writer.clock.now()
      let expense = ExpenseRecord(
        id: bankMessage?.referencedID ?? UUID.v7(at: now), amountMinor: minor, currency: currency, occurredOn: occurredOn, category: category,
        merchant: Self.text(merchant), note: Self.text(note), budget: budget.override, fromSavingsMinor: fromSavings, goal: goal, loggedAtMillis: AccrueClock.millis(now),
        loggedZone: writer.clock.deviceZone().identifier)
      if bankMessage?.referencedID != nil {
        let saved = try await writer.write { moment, transaction in
          try BudgetPick.requireLive(moved, in: transaction)
          return try ExpenseEdits.createIfAbsent(expense, today: moment.today, in: &transaction)?.id
        }
        if saved == nil {
          failure = PresentedError(headline: String(localized: "This bank transaction has already been imported.", table: "Money"), detail: nil)
        }
        return saved
      }
      guard let receipt else {
        return try await writer.write { moment, transaction in
          try BudgetPick.requireLive(moved, in: transaction)
          return try ExpenseEdits.create(expense, today: moment.today, in: &transaction).id
        }
      }
      return try await keepingPhoto { () async throws(ReceiptWriteError) in
        try await ReceiptWrites.create(expense, attaching: receipt.attachment, requiringLive: moved, blobs: receipt.blobs, writer: writer).id
      }
    } catch {
      failure = WritingErrors.presented(error, savingsIn: currency)
      if BudgetPick.isAbsentBudget(error), let budgets = try? await MoneyOptions.budgets(in: store) { budget.refresh(budgets) }
      return nil
    }
  }

  private func keepingPhoto(_ write: () async throws(ReceiptWriteError) -> UUID) async throws(AccrueWriteError) -> UUID? {
    do throws(ReceiptWriteError) {
      return try await write()
    } catch {
      switch error {
      case .blob(let error):
        failure = ReceiptCopy.photoNotKept(error)
        return nil
      case .write(let error): throw error
      }
    }
  }

  private func edited(_ expense: ExpenseRecord) -> ExpenseRecord? {
    guard case .success(let minor) = amount, case .success(let fromSavings) = fromSavings else { return nil }
    var edited = expense
    fields(minor: minor, fromSavings: fromSavings, budget: budget.written).apply(to: &edited)
    return edited
  }

  private func fields(minor: Int64, fromSavings: Int64?, budget: UUID?) -> Fields {
    Fields(
      minor: minor, category: category, occurredOn: occurredOn, note: Self.text(note), merchant: Self.text(merchant), budget: budget,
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
    var fromSavingsText = ""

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
    let budget: UUID?
    let fromSavings: Int64?
    let goal: UUID?

    func apply(to expense: inout ExpenseRecord) {
      expense.amountMinor = minor
      expense.category = category
      expense.occurredOn = occurredOn
      expense.note = note
      expense.merchant = merchant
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

  var goal: SavingsGoalRecord? {
    guard case .buying(let goal) = self else { return nil }
    return goal
  }
}
