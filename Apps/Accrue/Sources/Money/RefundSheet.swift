import AccrueCore
import Foundation
import ShadowAppShell
import ShadowDesignSystem
import SwiftUI

struct RefundSheet: View {
  @State private var model: RefundModel
  @State private var dismissGuard = ShadowDismissGuard()
  @Environment(\.dismiss) private var dismiss

  init(expense: ExpenseRecord, context: AccrueScreenContext, locale: Locale) {
    _model = State(initialValue: RefundModel(expense: expense, context: context, locale: locale))
  }

  var body: some View {
    Form {
      if let failure = model.failure {
        Section { ShadowValidationMessage(failure.text, identifier: MoneyAccessibilityID.refundFailure) }
      }
      Section {
        Picker(selection: $model.mode) {
          Text("Full refund", tableName: "Money").tag(RefundMode.full)
          Text("Partial refund", tableName: "Money").tag(RefundMode.partial)
        } label: {
          Text("Refund", tableName: "Money")
        }
        .pickerStyle(.segmented)
        .accessibilityIdentifier(MoneyAccessibilityID.refundMode)
        if model.mode == .full {
          MoneyDetailRow(
            label: Text("Amount refunded", tableName: "Money"), value: Text(verbatim: MoneyText.formatted(model.left, model.currency, locale: model.locale)),
            identifier: MoneyAccessibilityID.refundFullAmount)
        } else {
          MoneyAmountField(
            text: $model.amountText, currency: model.currency, issue: model.amountIssue, identifier: MoneyAccessibilityID.refundAmount,
            issueIdentifier: MoneyAccessibilityID.refundAmountIssue, label: Text("Amount refunded", tableName: "Money"))
        }
      } footer: {
        VStack(alignment: .leading, spacing: Spacing.space1) {
          ShadowSectionFooter(Text("The expense stays in your history with what was refunded.", tableName: "Money"))
          if let returned = model.returnedToSavings {
            ShadowSectionFooter(Text("\(MoneyText.formatted(returned, model.currency, locale: model.locale)) goes back to savings.", tableName: "Money"))
              .accessibilityIdentifier(MoneyAccessibilityID.refundReturnedNote)
          }
        }
      }
    }
    .formStyle(.grouped)
    .disabled(model.isSaving)
    .navigationTitle(Text("Refund", tableName: "Money"))
    .toolbar {
      ToolbarItem(placement: .cancellationAction) {
        Button {
          if dismissGuard.requestDismiss() { dismiss() }
        } label: {
          Text("Cancel", tableName: "Money")
        }
        .shadowBarItem()
        .keyboardShortcut(.cancelAction)
        .accessibilityIdentifier(MoneyAccessibilityID.refundCancel)
        .shadowDismissGuard(
          $dismissGuard, title: Text("Discard this refund?", tableName: "Money"), discardTitle: Text("Discard", tableName: "Money"),
          keepEditingTitle: Text("Keep Editing", tableName: "Money"), discardIdentifier: MoneyAccessibilityID.formDiscard,
          keepEditingIdentifier: MoneyAccessibilityID.formKeepEditing, onDiscard: { dismiss() }
        )
      }
      ToolbarItem(placement: .confirmationAction) {
        Button {
          Task { if await model.save() { dismiss() } }
        } label: {
          Text("Refund", tableName: "Money")
        }
        .shadowToolbarProminent()
        .disabled(!model.canSave)
        .keyboardShortcut(.defaultAction)
        .accessibilityIdentifier(MoneyAccessibilityID.refundSave)
      }
    }
    .onChange(of: model.hasChanges, initial: true) { dismissGuard.hasUnsavedChanges = model.hasChanges }
    .onChange(of: model.isSaving) { dismissGuard.isBusy = model.isSaving }
  }
}
