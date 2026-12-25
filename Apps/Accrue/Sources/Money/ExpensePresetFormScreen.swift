import AccrueCore
import Foundation
import ShadowAppShell
import ShadowDesignSystem
import SwiftUI

struct ExpensePresetFormScreen: View {
  let editing: UUID?
  var initial: ExpensePresetDraft?
  let context: AccrueScreenContext
  @State private var form: ExpensePresetForm?
  @State private var standing = Standing.loading
  @Environment(\.locale) private var locale

  private enum Standing: Equatable {
    case loading
    case gone
    case noBudget
    case failed(PresentedError)
  }

  var body: some View {
    Group {
      if let form {
        ExpensePresetFormFields(form: form)
      } else {
        switch standing {
        case .loading: ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
        case .gone:
          ShadowContentUnavailable(
            Text("That preset is no longer here", tableName: "Money"), systemImage: "bolt.circle",
            message: Text("It may have been deleted on another device.", tableName: "Money"), identifier: MoneyAccessibilityID.presetFormGone)
        case .noBudget:
          NoBudgetsYet(identifier: MoneyAccessibilityID.presetFormNoBudget, actionIdentifier: MoneyAccessibilityID.presetFormAddBudget)
        case .failed(let error):
          ShadowContentUnavailable(
            Text(verbatim: error.headline), kind: .error, message: error.detail.map { Text(verbatim: $0) }, identifier: MoneyAccessibilityID.presetFormLoadFailure)
        }
      }
    }
    .navigationTitle(editing == nil ? Text("New Preset", tableName: "Money") : Text("Preset", tableName: "Money"))
    .shadowScreen(.pushed)
    .task { await load() }
  }

  private func load() async {
    guard form == nil else { return }
    do {
      let options = try await MoneyOptions.load(context)
      guard let editing else {
        guard !options.budgets.currencies.isEmpty else {
          standing = .noBudget
          return
        }
        form = ExpensePresetForm(initial: initial, options: options, context: context, locale: locale)
        return
      }
      guard let entry = try await ExpensePresetReads.load(in: context.store).first(where: { $0.id == editing }) else {
        standing = .gone
        return
      }
      form = ExpensePresetForm(editing: entry.preset, options: options, context: context, locale: locale)
    } catch {
      standing = .failed(MoneyErrors.read(error))
    }
  }
}

private struct ExpensePresetFormFields: View {
  @Bindable var form: ExpensePresetForm
  @State private var isConfirmingDelete = false
  @Environment(\.dismiss) private var dismiss
  @Environment(\.locale) private var locale

  var body: some View {
    Form {
      MoneyFormFailure(failure: form.failure, identifier: MoneyAccessibilityID.presetFormFailure)
      if form.isReadOnly {
        Section {
          ShadowCallout(
            Text("This preset was set up in a newer version of Shadow Accrue", tableName: "Money"), message: Text("Update the app to change it.", tableName: "Money"),
            intent: .warning, identifier: MoneyAccessibilityID.presetFormReadOnly)
        }
      }
      Section {
        VStack(alignment: .leading, spacing: Spacing.space1) {
          MoneyFieldRow(label: Text("Name", tableName: "Money")) {
            TextField(text: $form.name, prompt: Text("Coffee, milk, shawarma…", tableName: "Money").shadowPrompt()) { Text("Name", tableName: "Money") }
              .accessibilityIdentifier(MoneyAccessibilityID.presetFormName)
          }
          if let issue = form.nameIssue { ShadowValidationMessage(Text(verbatim: issue), identifier: MoneyAccessibilityID.presetFormNameIssue) }
        }
        MoneyAmountField(
          text: $form.priceText, currency: form.currency, issue: form.priceIssue, identifier: MoneyAccessibilityID.presetFormPrice,
          issueIdentifier: MoneyAccessibilityID.presetFormPriceIssue, label: Text("Price", tableName: "Money"))
        Picker(selection: $form.currency) {
          ForEach(form.currencies, id: \.self) { code in Text(verbatim: MoneyText.currencyName(code, locale: locale)).tag(code) }
        } label: {
          Text("Currency", tableName: "Money")
        }
        .disabled(form.isEditing)
        .accessibilityIdentifier(MoneyAccessibilityID.presetFormCurrency)
        Picker(selection: $form.category) {
          ForEach(form.categories, id: \.self) { key in Text(verbatim: form.options.name(of: key)).tag(key) }
        } label: {
          Text("Category", tableName: "Money")
        }
        .accessibilityIdentifier(MoneyAccessibilityID.presetFormCategory)
        MoneyFieldRow(label: Text("Merchant", tableName: "Money")) {
          TextField(text: $form.merchant, prompt: Text("Optional", tableName: "Money").shadowPrompt()) { Text("Merchant", tableName: "Money") }
            .accessibilityIdentifier(MoneyAccessibilityID.presetFormMerchant)
        }
      } footer: {
        if form.isEditing { ShadowSectionFooter(Text("A preset keeps the currency it was made in.", tableName: "Money")) }
      }
      .disabled(form.isReadOnly)
      Section {
        Toggle(isOn: $form.asksQuantity) { Text("Ask how many", tableName: "Money") }
          .accessibilityIdentifier(MoneyAccessibilityID.presetFormAsksQuantity)
      } footer: {
        ShadowSectionFooter(Text("Tapping the preset asks how many to log first, for things you buy in numbers.", tableName: "Money"))
      }
      .disabled(form.isReadOnly)
      if form.isEditing {
        Section {
          Button(role: .destructive) {
            isConfirmingDelete = true
          } label: {
            Text("Delete Preset", tableName: "Money").dangerLabel()
          }
          .accessibilityIdentifier(MoneyAccessibilityID.presetFormDelete)
          .deletePresetDialog(form.trimmedName, isPresented: $isConfirmingDelete) { if await form.delete() { dismiss() } }
        }
      }
    }
    .moneyForm(
      MoneyFormState(
        discardTitle: Text("Discard your changes?", tableName: "Money"), hasChanges: form.hasChanges, isSaving: form.isSaving, canSave: form.canSave, failure: form.failure,
        cancelIdentifier: MoneyAccessibilityID.presetFormCancel, saveIdentifier: MoneyAccessibilityID.presetFormSave)
    ) { await form.save() != nil }
    .onChange(of: form.priceText) { form.edited() }
    .onChange(of: form.name) { form.edited() }
  }
}
