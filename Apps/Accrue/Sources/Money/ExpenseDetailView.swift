import AccrueCore
import Foundation
import ShadowAppShell
import ShadowDesignSystem
import SwiftUI

struct ExpenseDetailView: View {
  @State private var model: ExpenseDetailModel
  @State private var isEditing = false
  @State private var isRefunding = false
  @State private var isConfirmingDelete = false
  @Environment(\.dismiss) private var dismiss
  @Environment(\.locale) private var locale
  @Environment(AccrueNavigator.self) private var navigator: AccrueNavigator?

  init(id: UUID, context: AccrueScreenContext) {
    _model = State(initialValue: ExpenseDetailModel(id: id, context: context))
  }

  var body: some View {
    MoneyLoadState(model.history.state) { _ in
      if let deletion = model.deletion, model.expense == nil {
        deleted(deletion)
      } else if let expense = model.expense {
        content(expense)
      } else if model.isGone {
        ShadowContentUnavailable(
          Text("That expense is no longer here", tableName: "Money"), systemImage: "banknote",
          message: Text("It may have been deleted on another device.", tableName: "Money"),
          identifier: MoneyAccessibilityID.expenseGone)
      } else {
        ShadowContentUnavailable(
          Text("This expense can’t be read", tableName: "Money"), kind: .error,
          message: Text("It was written by a newer version of Shadow Accrue. Update the app to see it.", tableName: "Money"),
          identifier: MoneyAccessibilityID.expenseUnreadable)
      }
    }
    .navigationTitle(Text("Expense", tableName: "Money"))
    .toolbar {
      if let expense = model.expense {
        ToolbarItem {
          Button {
            isEditing = true
          } label: {
            Label(title: { Text("Edit", tableName: "Money") }, icon: { Image(systemName: "pencil") })
          }
          .keyboardShortcut("e", modifiers: [.command])
          .shadowBarItem()
          .accessibilityIdentifier(MoneyAccessibilityID.expenseEdit)
        }
        if model.canRefund {
          ToolbarItem {
            Button {
              isRefunding = true
            } label: {
              Label(title: { Text("Refund", tableName: "Money") }, icon: { Image(systemName: "arrow.uturn.backward") })
            }
            .disabled(model.isWorking)
            .shadowBarItem()
            .accessibilityIdentifier(MoneyAccessibilityID.expenseRefund)
          }
        }
        ToolbarItem {
          Button(role: .destructive) {
            isConfirmingDelete = true
          } label: {
            Label(title: { Text("Delete", tableName: "Money") }, icon: { Image(systemName: "trash") })
          }
          .disabled(model.isWorking)
          .shadowBarItem()
          .accessibilityIdentifier(MoneyAccessibilityID.expenseDelete)
          .shadowConfirmationDialog(Text("Delete this expense?", tableName: "Money"), isPresented: $isConfirmingDelete, titleVisibility: .visible) {
            Button(role: .destructive) {
              Task { await model.delete() }
            } label: {
              Text("Delete Expense", tableName: "Money")
            }
            .shadowDestructiveDialogAction()
            .accessibilityIdentifier(MoneyAccessibilityID.expenseDeleteConfirm)
            Button(role: .cancel) {
            } label: {
              Text("Cancel", tableName: "Money")
            }
            .shadowDialogCancelAction()
            .accessibilityIdentifier(MoneyAccessibilityID.expenseDeleteCancel)
          } message: {
            Text(verbatim: deleteDescription(expense))
          }
        }
        ToolbarItem {
          Menu {
            Button {
              navigator?.push(.money(.newPresetFrom(ExpensePresetDraft(saving: expense, categoryName: model.chargeName ?? model.categoryName(expense.category)))))
            } label: {
              Label(title: { Text("Save as Preset", tableName: "Money") }, icon: { Image(systemName: "bolt") })
            }
            .shadowMenuContent()
            .accessibilityIdentifier(MoneyAccessibilityID.expenseSaveAsPreset)
          } label: {
            Label(title: { Text("More", tableName: "Money") }, icon: { Image(systemName: "ellipsis") })
          }
          .disabled(model.isWorking)
          .shadowBarItem()
          .accessibilityIdentifier(MoneyAccessibilityID.expenseMore)
        }
      }
    }
    .sheet(isPresented: $isEditing) {
      if let expense = model.expense {
        NavigationStack { ExpenseFormScreen(editing: expense, context: model.context) }.shadowSheetStyle(.form)
      }
    }
    .sheet(isPresented: $isRefunding) {
      if let expense = model.expense {
        NavigationStack { RefundSheet(expense: expense, context: model.context, locale: locale) }.shadowSheetStyle(.partial)
      }
    }
    .shadowScreen(.pushed)
    .task { await model.run() }
  }

  private func content(_ expense: ExpenseRecord) -> some View {
    ScrollView {
      VStack(alignment: .leading, spacing: Spacing.space5) {
        if let failure = model.failure { MoneyFailureMessage(failure: failure, identifier: MoneyAccessibilityID.expenseFailure) }
        ShadowAdaptiveColumns(minColumnWidth: MoneyLayout.columnMinWidth) {
          summary(expense)
          details(expense)
          history
        }
      }
      .padding(Spacing.space4)
      .frame(maxWidth: .infinity)
    }
  }

  private func summary(_ expense: ExpenseRecord) -> some View {
    let typed = MoneyText.formatted(expense.amountMinor, expense.currency, locale: locale)
    return ShadowCard {
      Text(verbatim: typed).shadowFont(.largeTitle).monospacedDigit().foregroundStyle(ShadowColor.textPrimary)
        .accessibilityLabel(Text(verbatim: MoneyText.spoken(expense.amountMinor, expense.currency, locale: locale)))
        .accessibilityIdentifier(MoneyAccessibilityID.expenseSummary)
      if model.isUnbudgeted {
        MoneyProse(Text(verbatim: BudgetCopy.missingBudget(expense.currency))).accessibilityIdentifier(MoneyAccessibilityID.expenseUnbudgeted)
      }
      if let refund = model.refund {
        ShadowBadge(Text(verbatim: RefundLabels.badge(refund, currency: expense.currency, locale: locale)), systemImage: "arrow.uturn.backward")
          .accessibilityIdentifier(refund == .full ? MoneyAccessibilityID.expenseRefundedBadgeFull : MoneyAccessibilityID.expenseRefundedBadgePartial)
        if let before = model.amountBeforeRefund {
          MoneyProse(Text("Was \(MoneyText.formatted(before, expense.currency, locale: locale)), now \(typed).", tableName: "Money"))
            .accessibilityIdentifier(MoneyAccessibilityID.expenseRefundNote)
        } else {
          MoneyProse(Text("The amount was edited after the refund.", tableName: "Money")).accessibilityIdentifier(MoneyAccessibilityID.expenseRefundNote)
        }
      }
      ShadowFlowLayout {
        ShadowTag(Text(verbatim: model.categoryName(expense.category)), systemImage: MoneyLabels.categorySymbol(expense.category), identifier: MoneyAccessibilityID.expenseCategory)
        if expense.receipt != nil {
          ShadowBadge(Text("Receipt attached", tableName: "Money"), systemImage: "doc.text.image").accessibilityIdentifier(MoneyAccessibilityID.expenseReceiptBadge)
        }
      }
      if let receipt = expense.receipt {
        ReceiptViewerButton(receipt: receipt, subject: "\(title(expense)) · \(MoneyDates.text(expense.occurredOn, locale: locale))", context: model.context)
      }
    }
  }

  private func details(_ expense: ExpenseRecord) -> some View {
    ShadowCard {
      MoneyDetailRow(label: Text("Note", tableName: "Money"), value: Text(verbatim: expense.note ?? "—"), identifier: MoneyAccessibilityID.expenseNote)
      MoneyDetailRow(label: Text("Merchant", tableName: "Money"), value: Text(verbatim: expense.merchant ?? "—"), identifier: MoneyAccessibilityID.expenseMerchant)
      if let name = model.chargeName {
        MoneyDetailRow(label: Text("Subscription", tableName: "Money"), value: Text(verbatim: name), identifier: MoneyAccessibilityID.expenseSubscription)
      }
      MoneyDetailRow(
        label: Text("Date", tableName: "Money"), value: Text(verbatim: MoneyDates.text(expense.occurredOn, locale: locale)), identifier: MoneyAccessibilityID.expenseDate)
      MoneyDetailRow(
        label: Text("Logged", tableName: "Money"),
        value: Text(verbatim: MoneyDates.logged(millis: expense.loggedAtMillis, zone: expense.loggedZone, device: model.context.clock.deviceZone(), locale: locale)),
        identifier: MoneyAccessibilityID.expenseLogged)
      MoneyDetailRow(
        label: Text("Budget", tableName: "Money"), value: Text(verbatim: model.assignment.map { model.budgetName($0.budget) } ?? "—"),
        identifier: MoneyAccessibilityID.expenseBudget)
      if let part = model.fromSavings(locale: locale) {
        MoneyDetailRow(label: Text("From savings", tableName: "Money"), value: Text(verbatim: part), identifier: MoneyAccessibilityID.expenseFromSavings)
      }
      if let goal = model.goalName {
        MoneyDetailRow(label: Text("Goal", tableName: "Money"), value: Text(verbatim: goal), identifier: MoneyAccessibilityID.expenseGoal)
      }
    }
  }

  private var history: some View {
    MoneyCard(Text("Edit history", tableName: "Money")) {
      let lines = model.historyLines(locale: locale)
      if lines.isEmpty {
        MoneyProse(Text("No changes recorded yet.", tableName: "Money")).accessibilityIdentifier(MoneyAccessibilityID.expenseHistoryEmpty)
      }
      ForEach(lines) { line in
        VStack(alignment: .leading, spacing: Spacing.space05) {
          Text(verbatim: line.text).shadowFont(.subheadline).foregroundStyle(ShadowColor.textPrimary)
          Text(verbatim: line.when).shadowFont(.caption).foregroundStyle(ShadowColor.textSecondary)
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier(line.isRefund ? MoneyAccessibilityID.expenseRefundLine(line.id) : MoneyAccessibilityID.expenseHistoryLine(line.id))
      }
    }
  }

  private func deleted(_ deletion: ExpenseDetailModel.Deletion) -> some View {
    ShadowContentUnavailable(
      Text("Expense deleted.", tableName: "Money"), systemImage: "trash",
      message: deletion.canUndo ? nil : Text("An expense with a receipt can’t be brought back.", tableName: "Money"),
      identifier: MoneyAccessibilityID.expenseDeleted
    ) {
      VStack(spacing: Spacing.space2) {
        if let failure = model.failure { MoneyFailureMessage(failure: failure, identifier: MoneyAccessibilityID.expenseFailure) }
        if deletion.canUndo {
          Button {
            Task { await model.undo() }
          } label: {
            Text("Undo", tableName: "Money")
          }
          .buttonStyle(.shadowFilled)
          .disabled(model.isWorking)
          .accessibilityIdentifier(MoneyAccessibilityID.expenseUndo)
        }
        Button {
          dismiss()
        } label: {
          Text("Back to Expenses", tableName: "Money")
        }
        .buttonStyle(.shadowPlain)
        .accessibilityIdentifier(MoneyAccessibilityID.expenseBack)
      }
    }
  }

  private func deleteDescription(_ expense: ExpenseRecord) -> String {
    let amount = MoneyText.formatted(expense.amountMinor, expense.currency, locale: locale)
    let day = MoneyDates.text(expense.occurredOn, locale: locale)
    let removed = String(localized: "\(amount) · \(title(expense)) on \(day) leaves your expenses, budgets and totals, and its edit history goes with it.", table: "Money")
    return ([removed] + model.deletionNotes(locale: locale) + [expense.receipt.map { _ in ReceiptViewerButton.deletionNote }].compactMap(\.self)).joined(separator: " ")
  }

  private func title(_ expense: ExpenseRecord) -> String {
    expense.note ?? expense.merchant ?? model.chargeName ?? model.categoryName(expense.category)
  }
}

extension ExpensePresetDraft {
  init(saving expense: ExpenseRecord, categoryName: String) {
    self.init(
      name: expense.note ?? expense.merchant ?? categoryName, unitMinor: expense.amountMinor, currency: expense.currency, category: expense.category,
      merchant: expense.merchant)
  }
}
