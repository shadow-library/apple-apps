import AccrueCore
import Foundation
import ShadowAppShell
import ShadowDesignSystem
import ShadowStore
import SwiftUI

/// Adds a subscription, or edits or deletes one, once its record and the form's options have been read.
struct SubscriptionFormScreen: View {
  let editing: UUID?
  let context: AccrueScreenContext
  @State private var form: SubscriptionForm?
  @State private var loadFailure: PresentedError?
  @State private var isGone = false
  @State private var hasNoBudget = false
  @Environment(\.locale) private var locale

  var body: some View {
    Group {
      if let form {
        SubscriptionFormFields(form: form)
      } else if hasNoBudget {
        NoBudgetsYet(identifier: MoneyAccessibilityID.subscriptionFormNoBudget, actionIdentifier: MoneyAccessibilityID.subscriptionFormAddBudget)
      } else if isGone {
        ShadowContentUnavailable(
          Text("That subscription is no longer here", tableName: "Money"), systemImage: "repeat",
          message: Text("It may have been deleted on another device.", tableName: "Money"),
          identifier: MoneyAccessibilityID.subscriptionFormGone)
      } else if let loadFailure {
        ShadowContentUnavailable(
          Text(verbatim: loadFailure.headline), kind: .error, message: loadFailure.detail.map { Text(verbatim: $0) }, identifier: MoneyAccessibilityID.subscriptionFormLoadFailure)
      } else {
        ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
      }
    }
    .navigationTitle(editing == nil ? Text("Add Subscription", tableName: "Money") : Text("Subscription", tableName: "Money"))
    .shadowScreen(.pushed)
    .task { await load() }
  }

  private func load() async {
    guard form == nil else { return }
    do {
      guard let editing else {
        let options = try await MoneyOptions.load(context)
        hasNoBudget = options.budgets.currencies.isEmpty
        if !hasNoBudget { form = SubscriptionForm(options: options, context: context, locale: locale) }
        return
      }
      form = try await SubscriptionForm.load(editing, context: context, locale: locale)
      isGone = form == nil
    } catch {
      loadFailure = MoneyErrors.read(error)
    }
  }
}

private struct SubscriptionFormFields: View {
  @Bindable var form: SubscriptionForm
  @State private var isConfirmingDelete = false
  @Environment(\.dismiss) private var dismiss
  @Environment(\.locale) private var locale

  var body: some View {
    Form {
      MoneyFormFailure(failure: form.failure, identifier: MoneyAccessibilityID.subscriptionFormFailure)
      if form.isReadOnly {
        Section {
          ShadowCallout(
            Text("This subscription was set up in a newer version of Shadow Accrue", tableName: "Money"),
            message: Text("Update the app to change it.", tableName: "Money"), intent: .warning, identifier: MoneyAccessibilityID.subscriptionFormReadOnly
          )
        }
      }
      Section {
        VStack(alignment: .leading, spacing: Spacing.space1) {
          MoneyFieldRow(label: Text("Name", tableName: "Money")) {
            TextField(text: $form.name, prompt: Text("Streaming, gym, cloud storage…", tableName: "Money").shadowPrompt()) { Text("Name", tableName: "Money") }
              .accessibilityIdentifier(MoneyAccessibilityID.subscriptionFormName)
          }
          if let issue = form.nameIssue { ShadowValidationMessage(Text(verbatim: issue), identifier: MoneyAccessibilityID.subscriptionFormNameIssue) }
        }
        MoneyAmountField(
          text: $form.amountText, currency: form.currency, issue: form.amountIssue, identifier: MoneyAccessibilityID.subscriptionFormAmount,
          issueIdentifier: MoneyAccessibilityID.subscriptionFormAmountIssue)
        Picker(selection: $form.currency) {
          ForEach(form.currencies, id: \.self) { code in Text(verbatim: MoneyText.currencyName(code, locale: locale)).tag(code) }
        } label: {
          Text("Currency", tableName: "Money")
        }
        .accessibilityIdentifier(MoneyAccessibilityID.subscriptionFormCurrency)
      }
      .disabled(form.isReadOnly)
      Section {
        Picker(selection: $form.frequency) {
          ForEach(SubscriptionForm.frequencies, id: \.self) { frequency in Text(verbatim: MoneyLabels.frequency(frequency)).tag(frequency) }
        } label: {
          Text("Frequency", tableName: "Money")
        }
        .accessibilityIdentifier(MoneyAccessibilityID.subscriptionFormFrequency)
        if form.frequency == .custom {
          Stepper(value: $form.customIntervalDays, in: SubscriptionForm.customDays) {
            Text("Every \(form.customIntervalDays) days", tableName: "Money")
          }
          .accessibilityIdentifier(MoneyAccessibilityID.subscriptionFormCustomInterval)
        }
        LocalDatePicker(
          title: Text("Next due date", tableName: "Money"), identifier: MoneyAccessibilityID.subscriptionFormNextDue, date: $form.nextDue, earliest: form.earliestDue,
          latest: nil)
        if let issue = form.dueIssue { ShadowValidationMessage(Text(verbatim: issue), identifier: MoneyAccessibilityID.subscriptionFormDueIssue) }
        Picker(selection: $form.category) {
          ForEach(form.categories, id: \.key) { entry in Text(verbatim: form.options.name(of: entry.key)).tag(entry.key) }
        } label: {
          Text("Category", tableName: "Money")
        }
        .accessibilityIdentifier(MoneyAccessibilityID.subscriptionFormCategory)
      }
      .disabled(form.isReadOnly)
      BudgetChipSection(
        pick: $form.budget, currency: form.currency, date: form.nextDue, footnote: Text("Every charge it writes counts in this budget.", tableName: "Money")
      )
      .disabled(form.isReadOnly)
      Section {
        Toggle(isOn: $form.reminderEnabled) { Text("Remind me", tableName: "Money") }
          .accessibilityIdentifier(MoneyAccessibilityID.subscriptionFormReminder)
        if form.reminderEnabled {
          Picker(selection: $form.reminderLead) {
            ForEach(SubscriptionReminderLead.allCases, id: \.self) { lead in Text(verbatim: MoneyLabels.reminderLead(lead)).tag(lead) }
          } label: {
            Text("When", tableName: "Money")
          }
          .accessibilityIdentifier(MoneyAccessibilityID.subscriptionFormReminderLead)
        }
      } footer: {
        ShadowSectionFooter(Text("Nothing is ever charged for you — each cycle waits for your confirmation.", tableName: "Money"))
      }
      .disabled(form.isReadOnly)
      if form.isEditing {
        Section {
          if form.canPause {
            Button {
              Task { if await form.pause() { dismiss() } }
            } label: {
              Text("Pause Subscription", tableName: "Money")
            }
            .disabled(form.hasChanges)
            .accessibilityIdentifier(MoneyAccessibilityID.subscriptionFormPause)
          }
          Button(role: .destructive) {
            isConfirmingDelete = true
          } label: {
            Text("Delete Subscription", tableName: "Money").dangerLabel()
          }
          .accessibilityIdentifier(MoneyAccessibilityID.subscriptionFormDelete)
          .shadowConfirmationDialog(Text("Delete this subscription?", tableName: "Money"), isPresented: $isConfirmingDelete, titleVisibility: .visible) {
            Button(role: .destructive) {
              Task { if await form.delete() { dismiss() } }
            } label: {
              Text("Delete Subscription", tableName: "Money")
            }
            .shadowDestructiveDialogAction()
            .accessibilityIdentifier(MoneyAccessibilityID.subscriptionFormDeleteConfirm)
            Button(role: .cancel) {
            } label: {
              Text("Cancel", tableName: "Money")
            }
            .shadowDialogCancelAction()
            .accessibilityIdentifier(MoneyAccessibilityID.subscriptionFormDeleteCancel)
          } message: {
            Text("Its confirmed charges stay as expenses.", tableName: "Money")
          }
        }
      }
    }
    .moneyForm(
      MoneyFormState(
        discardTitle: Text("Discard your changes?", tableName: "Money"), hasChanges: form.hasChanges, isSaving: form.isSaving, canSave: form.canSave, failure: form.failure,
        cancelIdentifier: MoneyAccessibilityID.subscriptionFormCancel, saveIdentifier: MoneyAccessibilityID.subscriptionFormSave)
    ) { await form.save() != nil }
    .onChange(of: form.amountText) { form.edited() }
  }
}
