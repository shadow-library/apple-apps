import AccrueCore
import Foundation
import ShadowAppShell
import ShadowDesignSystem
import SwiftUI

struct ExpenseFormScreen: View {
  let editing: ExpenseRecord?
  var prefill: ExpensePrefill?
  var buying: UUID?
  var bankMessage: BankMessageExpense?
  let context: AccrueScreenContext
  @State private var form: ExpenseForm?
  @State private var presets: [ExpensePresetEntry] = []
  @State private var loadFailure: PresentedError?
  @State private var hasNoBudget = false
  @State private var possibleBankMessageDuplicate = false
  @Environment(\.locale) private var locale
  @Environment(\.dismiss) private var dismiss
  @Environment(SyncRuntimes.self) private var sync: SyncRuntimes?
  @Environment(AIServices.self) private var services: AIServices?

  var body: some View {
    Group {
      if let form {
        ExpenseFormFields(form: form, presets: presets, possibleBankMessageDuplicate: possibleBankMessageDuplicate)
      } else if hasNoBudget {
        NoBudgetsYet(identifier: MoneyAccessibilityID.expenseFormNoBudget, actionIdentifier: MoneyAccessibilityID.expenseFormAddBudget)
      } else if let loadFailure {
        ShadowContentUnavailable(
          Text(verbatim: loadFailure.headline), kind: .error, message: loadFailure.detail.map { Text(verbatim: $0) }, identifier: MoneyAccessibilityID.expenseFormLoadFailure)
      } else {
        ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
      }
    }
    .navigationTitle(editing == nil ? Text("Add Expense", tableName: "Money") : Text("Edit Expense", tableName: "Money"))
    .toolbar {
      if bankMessage != nil, form == nil {
        ToolbarItem(placement: .cancellationAction) {
          Button {
            dismiss()
          } label: {
            Text("Cancel", tableName: "Money")
          }
          .accessibilityIdentifier(MoneyAccessibilityID.bankMessageCancel)
        }
      }
    }
    .shadowScreen(.pushed)
    .task {
      guard form == nil else { return }
      do {
        let options = try await MoneyOptions.load(context)
        if editing == nil, options.budgets.currencies(on: options.today).isEmpty {
          hasNoBudget = true
          return
        }
        if let bankMessage {
          guard options.budgets.currencies(on: bankMessage.occurredOn).contains(bankMessage.currency) else {
            loadFailure = PresentedError(headline: String(localized: "Add a budget in INR before importing this alert.", table: "Money"), detail: nil)
            return
          }
          guard bankMessage.occurredOn <= options.today else {
            loadFailure = PresentedError(headline: String(localized: "This alert has a future transaction date.", table: "Money"), detail: nil)
            return
          }
          let dates = DateSpan(start: bankMessage.occurredOn, end: bankMessage.occurredOn).map(ExpenseDates.span) ?? .any
          let filter = ExpenseFilter(dates: dates, currencies: [bankMessage.currency])
          let expenses = try await MoneyReads.expenses(in: context.store, matching: ExpenseQuery(filter: filter))
          possibleBankMessageDuplicate = expenses.rows.items.contains { $0.expense.amountMinor == bankMessage.amountMinor }
        }
        let goal = buying.flatMap(options.savings.goal)
        if buying != nil, goal == nil {
          loadFailure = PresentedError(headline: String(localized: "That goal is no longer here", table: "Money"), detail: nil)
          return
        }
        let mode = goal.map { ExpenseForm.Mode.buying($0) } ?? mode
        let receipt = editing?.receipt == nil && bankMessage == nil ? ReceiptDraft(context: context, sync: sync, services: services) : nil
        if mode == .create { presets = (try? await ExpensePresetReads.load(in: context.store)) ?? [] }
        form = ExpenseForm(
          mode: mode, options: options, context: context, locale: locale, receipt: receipt, bankMessage: bankMessage)
      } catch {
        loadFailure = MoneyErrors.read(error)
      }
    }
  }
}

extension ExpenseFormScreen {
  private var mode: ExpenseForm.Mode {
    if let editing { return .edit(editing) }
    if let bankMessage {
      return .prefilled(
        ExpensePrefill(
          amountMinor: bankMessage.amountMinor, currency: bankMessage.currency, category: MoneyBook.uncategorised ?? MoneyBook.builtInCategories[0],
          merchant: bankMessage.merchant, note: nil))
    }
    return prefill.map { .prefilled($0) } ?? .create
  }
}

private struct ExpenseFormFields: View {
  @Bindable var form: ExpenseForm
  let presets: [ExpensePresetEntry]
  let possibleBankMessageDuplicate: Bool
  @Environment(\.dismiss) private var dismiss
  @Environment(\.locale) private var locale

  var body: some View {
    Form {
      MoneyFormFailure(failure: form.failure, identifier: MoneyAccessibilityID.expenseFormFailure)
      if possibleBankMessageDuplicate {
        Section {
          ShadowCallout(
            Text("Possible duplicate", tableName: "Money"),
            message: Text("An expense for this amount and date is already logged. Save only if this is a separate purchase.", tableName: "Money"),
            intent: .warning, identifier: MoneyAccessibilityID.bankMessagePossibleDuplicate)
        }
      }
      if !presets.isEmpty {
        Section {
          ExpensePresetChips(entries: presets, chipID: MoneyAccessibilityID.expenseFormPresetChip, mode: .fills { form.fill($0) })
        } header: {
          Text("Your presets", tableName: "Money").foregroundStyle(ShadowColor.textSecondary).accessibilityIdentifier(MoneyAccessibilityID.expenseFormPresetsHeading)
        }
      }
      Section {
        MoneyAmountField(
          text: $form.amountText, currency: form.currency, issue: form.amountIssue, identifier: MoneyAccessibilityID.expenseFormAmount,
          issueIdentifier: MoneyAccessibilityID.expenseFormAmountIssue)
        Picker(selection: Binding(get: { form.currency }, set: { form.select($0) })) {
          ForEach(form.currencies, id: \.self) { code in Text(verbatim: code.code).tag(code) }
        } label: {
          Text("Currency", tableName: "Money")
        }
        .disabled(!form.canChangeCurrency || form.currencies.count < 2)
        .accessibilityIdentifier(MoneyAccessibilityID.expenseFormCurrency)
      } footer: {
        VStack(alignment: .leading, spacing: Spacing.space1) {
          if let note = form.refundNote {
            ShadowSectionFooter(Text(verbatim: note)).accessibilityIdentifier(MoneyAccessibilityID.expenseFormRefundNote)
          }
          if form.isEditing {
            ShadowSectionFooter(Text("A saved expense keeps its currency. To use another, delete it and add it again.", tableName: "Money"))
              .accessibilityIdentifier(MoneyAccessibilityID.expenseFormCurrencyLocked)
          } else {
            ShadowSectionFooter(Text("Enter what your account was charged. To spend in another currency, add a budget in it.", tableName: "Money"))
          }
        }
      }
      Section {
        Picker(selection: $form.category) {
          ForEach(form.categories, id: \.self) { key in Text(verbatim: form.options.name(of: key)).tag(key) }
        } label: {
          Text("Category", tableName: "Money")
        }
        .accessibilityIdentifier(MoneyAccessibilityID.expenseFormCategory)
        LocalDatePicker(
          title: Text("Date", tableName: "Money"), identifier: MoneyAccessibilityID.expenseFormDate, date: $form.occurredOn, earliest: nil, latest: form.latestDate)
        if let issue = form.periodIssue { ShadowValidationMessage(Text(verbatim: issue), identifier: MoneyAccessibilityID.expenseFormPeriodIssue) }
      } footer: {
        if let note = form.closedPeriodNote {
          ShadowSectionFooter(Text(verbatim: note)).accessibilityIdentifier(MoneyAccessibilityID.expenseFormClosedNote)
        }
      }
      BudgetChipSection(pick: $form.budget, currency: form.currency, date: form.occurredOn)
      if form.offersSavings { SavingsDrawSection(form: form) }
      Section {
        MoneyFieldRow(label: Text("Note", tableName: "Money")) {
          TextField(text: $form.note, prompt: Text("What was it for?", tableName: "Money").shadowPrompt()) { Text("Note", tableName: "Money") }
            .accessibilityIdentifier(MoneyAccessibilityID.expenseFormNote)
        }
        MoneyFieldRow(label: Text("Merchant", tableName: "Money")) {
          TextField(text: $form.merchant, prompt: Text("Optional", tableName: "Money").shadowPrompt()) { Text("Merchant", tableName: "Money") }
            .accessibilityIdentifier(MoneyAccessibilityID.expenseFormMerchant)
        }
      }
      ReceiptFormSection(form: form)
    }
    .receiptConsentPrompt(for: form.receipt)
    .moneyForm(
      MoneyFormState(
        discardTitle: Text("Discard this expense?", tableName: "Money"), hasChanges: form.hasChanges, isSaving: form.isSaving, canSave: form.canSave, failure: form.failure,
        cancelIdentifier: MoneyAccessibilityID.expenseFormCancel, saveIdentifier: MoneyAccessibilityID.expenseFormSave)
    ) { await form.save() != nil }
    .onChange(of: form.amountText) { form.edited() }
    .onChange(of: form.fromSavingsText) { form.edited() }
  }
}
