import AccrueCore
import Foundation
import ShadowAppShell
import ShadowDesignSystem
import SwiftUI

struct ExpenseFormScreen: View {
  let editing: ExpenseRecord?
  var prefill: ExpensePrefill?
  var bankMessage: BankMessageExpense?
  let context: AccrueScreenContext
  @State private var form: ExpenseForm?
  @State private var presets: [ExpensePresetEntry] = []
  @State private var loadFailure: PresentedError?
  @State private var possibleBankMessageDuplicate = false
  @Environment(\.locale) private var locale
  @Environment(\.dismiss) private var dismiss
  @Environment(SyncRuntimes.self) private var sync: SyncRuntimes?
  @Environment(AIServices.self) private var services: AIServices?

  var body: some View {
    Group {
      if let form {
        ExpenseFormFields(form: form, presets: presets, possibleBankMessageDuplicate: possibleBankMessageDuplicate)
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
        if let bankMessage {
          guard options.currencies(including: nil).contains(bankMessage.currency) else {
            loadFailure = PresentedError(headline: String(localized: "Enable INR in Settings before importing this alert.", table: "Money"), detail: nil)
            return
          }
          guard bankMessage.occurredOn <= options.deviceToday else {
            loadFailure = PresentedError(headline: String(localized: "This alert has a future transaction date.", table: "Money"), detail: nil)
            return
          }
          let dates = DateSpan(start: bankMessage.occurredOn, end: bankMessage.occurredOn).map(ExpenseDates.span) ?? .any
          let filter = ExpenseFilter(dates: dates, currencies: [bankMessage.currency])
          let expenses = try await MoneyReads.expenses(in: context.store, matching: ExpenseQuery(filter: filter))
          possibleBankMessageDuplicate = expenses.rows.items.contains { $0.expense.amountMinor == bankMessage.amountMinor }
        }
        let receipt = editing == nil && bankMessage == nil ? ReceiptDraft(context: context, sync: sync, services: services) : nil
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
  @State private var dismissGuard = ShadowDismissGuard()
  @State private var usesOwnRate = false
  @Environment(\.dismiss) private var dismiss
  @Environment(\.locale) private var locale

  var body: some View {
    Form {
      if let failure = form.failure {
        Section { ShadowValidationMessage(failure.text, identifier: MoneyAccessibilityID.expenseFormFailure) }
      }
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
          ForEach(form.currencies, id: \.self) { code in Text(verbatim: MoneyText.currencyName(code, locale: locale)).tag(code) }
        } label: {
          Text("Currency", tableName: "Money")
        }
        .disabled(!form.canChangeCurrency)
        .accessibilityIdentifier(MoneyAccessibilityID.expenseFormCurrency)
      } footer: {
        if !form.canChangeCurrency {
          Text("A saved expense keeps its currency. To use another, delete it and add it again.", tableName: "Money")
            .accessibilityIdentifier(MoneyAccessibilityID.expenseFormCurrencyLocked)
        } else if let preview = form.preview(locale: locale) {
          Text(verbatim: preview).accessibilityIdentifier(MoneyAccessibilityID.expenseFormPreview)
        }
        if let note = form.refundNote {
          Text(verbatim: note).accessibilityIdentifier(MoneyAccessibilityID.expenseFormRefundNote)
        }
      }
      if form.offersRate, let home = form.options.home {
        Section {
          if usesOwnRate || !form.rateText.isEmpty {
            MoneyRateField(
              text: $form.rateText, currency: form.currency, home: home, issue: form.rateIssue, identifier: MoneyAccessibilityID.expenseFormRate,
              issueIdentifier: MoneyAccessibilityID.expenseFormRateIssue)
          } else {
            Button {
              usesOwnRate = true
            } label: {
              Text("Use My Own Rate", tableName: "Money")
            }
            .accessibilityIdentifier(MoneyAccessibilityID.expenseFormUseOwnRate)
          }
        } header: {
          Text("Exchange rate", tableName: "Money").foregroundStyle(ShadowColor.textSecondary)
        } footer: {
          Text(
            "The European Central Bank’s rate for the expense’s date is used once it’s published. A rate you enter converts this expense only.", tableName: "Money"
          ).foregroundStyle(ShadowColor.textSecondary)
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
        if form.isEditing, let preview = form.preview(locale: locale) {
          Text(verbatim: preview).accessibilityIdentifier(MoneyAccessibilityID.expenseFormDatePreview)
        }
      }
      if let pick = form.budget {
        BudgetChipSection(
          pick: Binding(get: { form.budget ?? pick }, set: { form.budget = $0 }), currency: form.currency, date: form.occurredOn)
      }
      if form.options.savings != nil {
        SavingsDrawSection(form: form)
      }
      Section {
        MoneyFieldRow(label: Text("Note", tableName: "Money")) {
          TextField(text: $form.note, prompt: Text("What was it for?", tableName: "Money")) { Text("Note", tableName: "Money") }
            .accessibilityIdentifier(MoneyAccessibilityID.expenseFormNote)
        }
        MoneyFieldRow(label: Text("Merchant", tableName: "Money")) {
          TextField(text: $form.merchant, prompt: Text("Optional", tableName: "Money")) { Text("Merchant", tableName: "Money") }
            .accessibilityIdentifier(MoneyAccessibilityID.expenseFormMerchant)
        }
      }
      ReceiptFormSection(form: form)
    }
    .formStyle(.grouped)
    .disabled(form.isSaving)
    .toolbar {
      ToolbarItem(placement: .cancellationAction) {
        Button {
          requestDismiss()
        } label: {
          Text("Cancel", tableName: "Money")
        }
        .keyboardShortcut(.cancelAction)
        .accessibilityIdentifier(MoneyAccessibilityID.expenseFormCancel)
      }
      ToolbarItem(placement: .confirmationAction) {
        Button {
          Task { if await form.save() != nil { dismiss() } }
        } label: {
          form.isEditing ? Text("Save Changes", tableName: "Money") : Text("Save Expense", tableName: "Money")
        }
        .disabled(!form.canSave)
        .keyboardShortcut(.defaultAction)
        .accessibilityIdentifier(MoneyAccessibilityID.expenseFormSave)
      }
    }
    .navigationBarBackButtonHidden()
    .shadowDismissGuard(
      $dismissGuard, title: Text("Discard this expense?", tableName: "Money"), discardTitle: Text("Discard", tableName: "Money"),
      keepEditingTitle: Text("Keep Editing", tableName: "Money"), onDiscard: { dismiss() }
    )
    .onChange(of: form.hasChanges, initial: true) { dismissGuard.hasUnsavedChanges = form.hasChanges }
    .onChange(of: form.isSaving) { dismissGuard.isBusy = form.isSaving }
    .onChange(of: form.amountText) { form.edited() }
    .onChange(of: form.rateText) { form.edited() }
    .onChange(of: form.fromSavingsText) { form.edited() }
    .onChange(of: form.goal) { form.edited() }
  }

  private func requestDismiss() {
    if dismissGuard.requestDismiss() { dismiss() }
  }
}
