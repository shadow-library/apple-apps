import AccrueCore
import Foundation
import ShadowAppShell
import ShadowDesignSystem
import ShadowStore
import SwiftUI

/// Adds a goal or edits one, once savings have been read for the currencies a goal can be in and the account's day.
struct GoalFormScreen: View {
  let editing: UUID?
  var currency: CurrencyCode?
  let context: AccrueScreenContext
  @State private var form: GoalForm?
  @State private var standing = Standing.loading
  @Environment(\.locale) private var locale

  private enum Standing: Equatable {
    case loading
    case noBudget
    case gone
    case full
    case failed(PresentedError)
  }

  var body: some View {
    Group {
      if let form {
        GoalFormFields(form: form)
      } else {
        switch standing {
        case .loading: ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
        case .noBudget:
          NoBudgetsYet(identifier: MoneyAccessibilityID.goalFormNoBudget, actionIdentifier: MoneyAccessibilityID.goalFormAddBudget)
        case .gone:
          ShadowContentUnavailable(
            Text("That goal is no longer here", tableName: "Money"), systemImage: "star.circle",
            message: Text("It may have been deleted on another device.", tableName: "Money"),
            identifier: MoneyAccessibilityID.goalFormGone)
        case .full:
          ShadowContentUnavailable(
            Text("No room for another goal", tableName: "Money"), systemImage: "star.circle",
            message: Text(verbatim: GoalCopy.limit(SavingsRules.maximumActiveGoals)), identifier: MoneyAccessibilityID.goalFormFull)
        case .failed(let error):
          ShadowContentUnavailable(
            Text(verbatim: error.headline), kind: .error, message: error.detail.map { Text(verbatim: $0) }, identifier: MoneyAccessibilityID.goalFormLoadFailure)
        }
      }
    }
    .navigationTitle(editing == nil ? Text("Add Goal", tableName: "Money") : Text("Edit Goal", tableName: "Money"))
    .shadowScreen(.pushed)
    .task { await load() }
  }

  private func load() async {
    guard form == nil else { return }
    do {
      let today = try await context.today().date
      let snapshot = try await context.store.read({ transaction in try SavingsSnapshot.load(in: transaction, today: today) })
      guard let editing else {
        let offered = snapshot.goalCurrencies
        guard let first = offered.first else {
          standing = snapshot.budgeted.isEmpty ? .noBudget : .full
          return
        }
        let chosen = currency.flatMap { offered.contains($0) ? $0 : nil } ?? first
        form = GoalForm(currency: chosen, from: offered, today: snapshot.overview.today, context: context, locale: locale)
        return
      }
      guard let goal = snapshot.goal(editing) else {
        standing = .gone
        return
      }
      form = GoalForm(editing: goal, today: snapshot.overview.today, context: context, locale: locale)
    } catch {
      standing = .failed(MoneyErrors.read(error))
    }
  }
}

private struct GoalFormFields: View {
  @Bindable var form: GoalForm
  @State private var dismissGuard = ShadowDismissGuard()
  @Environment(\.dismiss) private var dismiss
  @Environment(\.locale) private var locale

  var body: some View {
    Form {
      if let failure = form.failure {
        Section { ShadowValidationMessage(failure.text, identifier: MoneyAccessibilityID.goalFormFailure) }
      }
      Section {
        MoneyFieldRow(label: Text("Name", tableName: "Money")) {
          TextField(text: $form.name, prompt: Text("New bike", tableName: "Money")) { Text("Name", tableName: "Money") }
            .accessibilityIdentifier(MoneyAccessibilityID.goalFormName)
        }
      }
      Section {
        GoalSymbolPicker(symbols: form.symbols, selection: $form.symbol)
      } header: {
        Text("Symbol", tableName: "Money").foregroundStyle(ShadowColor.textSecondary)
      }
      Section {
        if form.currencies.count > 1 {
          Picker(selection: $form.currency) {
            ForEach(form.currencies, id: \.self) { code in Text(verbatim: MoneyText.currencyName(code, locale: locale)).tag(code) }
          } label: {
            Text("Currency", tableName: "Money")
          }
          .accessibilityIdentifier(MoneyAccessibilityID.goalFormCurrency)
        }
        MoneyAmountField(
          text: $form.targetText, currency: form.currency, issue: form.targetIssue, identifier: MoneyAccessibilityID.goalFormTarget,
          issueIdentifier: MoneyAccessibilityID.goalFormTargetIssue, label: Text("Target", tableName: "Money"))
        Toggle(isOn: $form.hasTargetDate) { Text("Target date", tableName: "Money") }
          .accessibilityIdentifier(MoneyAccessibilityID.goalFormHasDate)
        if form.hasTargetDate {
          LocalDatePicker(
            title: Text("By", tableName: "Money"), identifier: MoneyAccessibilityID.goalFormDate, date: $form.targetDate, earliest: form.today, latest: nil)
        }
      } header: {
        Text("Target", tableName: "Money").foregroundStyle(ShadowColor.textSecondary)
      } footer: {
        if form.canChangeTarget {
          Text(
            "Filled from your \(form.currency.code) savings. They fill your goals in order, after paying back anything borrowed. A date shows what it needs each month to arrive on time.",
            tableName: "Money")
        } else {
          Text("This goal is no longer filling, so its target and date stay as they were.", tableName: "Money")
        }
      }
      .disabled(!form.canChangeTarget)
    }
    .formStyle(.grouped)
    .disabled(form.isSaving)
    .toolbar {
      ToolbarItem(placement: .cancellationAction) {
        Button {
          if dismissGuard.requestDismiss() { dismiss() }
        } label: {
          Text("Cancel", tableName: "Money")
        }
        .keyboardShortcut(.cancelAction)
        .accessibilityIdentifier(MoneyAccessibilityID.goalFormCancel)
      }
      ToolbarItem(placement: .confirmationAction) {
        Button {
          Task { if await form.save() != nil { dismiss() } }
        } label: {
          form.isEditing ? Text("Save Changes", tableName: "Money") : Text("Save Goal", tableName: "Money")
        }
        .disabled(!form.canSave)
        .keyboardShortcut(.defaultAction)
        .accessibilityIdentifier(MoneyAccessibilityID.goalFormSave)
      }
    }
    .navigationBarBackButtonHidden()
    .shadowDismissGuard(
      $dismissGuard, title: Text("Discard your changes?", tableName: "Money"), discardTitle: Text("Discard", tableName: "Money"),
      keepEditingTitle: Text("Keep Editing", tableName: "Money"), onDiscard: { dismiss() }
    )
    .onChange(of: form.hasChanges, initial: true) { dismissGuard.hasUnsavedChanges = form.hasChanges }
    .onChange(of: form.isSaving) { dismissGuard.isBusy = form.isSaving }
    .onChange(of: form.targetText) { form.edited() }
    .onChange(of: form.name) { form.edited() }
  }
}

/// The goal's symbol from a small set, each one named for VoiceOver.
private struct GoalSymbolPicker: View {
  let symbols: [String]
  @Binding var selection: String

  var body: some View {
    ShadowFlowLayout(spacing: Spacing.space2) {
      ForEach(symbols, id: \.self) { symbol in
        let isSelected = symbol == selection
        Button {
          selection = symbol
        } label: {
          Image(systemName: symbol)
            .imageScale(.large)
            .frame(minWidth: Spacing.space10, minHeight: Spacing.space10)
            .foregroundStyle(isSelected ? ShadowColor.onAccent : ShadowColor.textPrimary)
            .background(isSelected ? ShadowColor.accent : ShadowColor.surfaceWell, in: RoundedRectangle(cornerRadius: Radius.md, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(verbatim: GoalCopy.symbolName(symbol)))
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .accessibilityIdentifier(MoneyAccessibilityID.goalFormSymbol(symbol))
      }
    }
    .padding(.vertical, Spacing.space1)
  }
}
