import AccrueCore
import Foundation
import ShadowAppShell
import ShadowDesignSystem
import ShadowStore
import SwiftUI

/// What the expense form needs to offer paying part from savings, read once when it opens: savings as they stand (what can be drawn, the goals) and the
/// budget book the one-off threshold of the expense's budget comes from. `ExpenseEdits` checks it all again inside the write.
nonisolated struct SavingsDrawOptions: Sendable, Equatable {
  let overview: SavingsOverview
  let book: BudgetBook

  static func load(in transaction: ReadTransaction, today: LocalDate) throws -> SavingsDrawOptions {
    let savings = try SavingsBook.load(from: transaction)
    return SavingsDrawOptions(overview: try SavingsOverview.make(savings, today: today), book: savings.budgets)
  }

  func goal(_ id: UUID) -> SavingsGoalRecord? {
    overview.pots.lazy.flatMap { $0.allocation.active + $0.allocation.settled }.first { $0.goal.id == id }?.goal
  }

  func oneOffThreshold(of budget: LiveBudget, on date: LocalDate) -> OneOffThreshold {
    book.oneOffThreshold(of: budget, on: date, today: overview.today)
  }
}

struct GoalChoice: Hashable, Identifiable {
  let id: UUID
  let name: String
}

/// "Pay part from savings" on the expense form: the part in the expense's currency, the goal it buys, and what the core will hold the draw to.
struct SavingsDrawSection: View {
  @Bindable var form: ExpenseForm
  @Environment(\.locale) private var locale

  var body: some View {
    Section {
      MoneyAmountField(
        text: $form.fromSavingsText, currency: form.currency, issue: form.fromSavingsIssue, identifier: MoneyAccessibilityID.expenseFormFromSavings,
        issueIdentifier: MoneyAccessibilityID.expenseFormFromSavingsIssue, label: Text("From savings", tableName: "Money"))
      Picker(selection: $form.goal) {
        Text("No goal", tableName: "Money").tag(UUID?.none)
        ForEach(form.goalChoices) { choice in Text(verbatim: choice.name).tag(Optional(choice.id)) }
      } label: {
        Text("Buys a goal", tableName: "Money")
      }
      .pickerStyle(.menu)
      .accessibilityIdentifier(MoneyAccessibilityID.expenseFormGoal)
    } header: {
      Text("Pay part from savings", tableName: "Money").foregroundStyle(ShadowColor.textSecondary)
    } footer: {
      VStack(alignment: .leading, spacing: Spacing.space1) {
        ForEach(form.savingsNoteEntries(locale: locale), id: \.self) { note in
          Text(verbatim: note.text).accessibilityIdentifier(Self.identifier(of: note.kind))
        }
      }
    }
  }

  private static func identifier(of kind: SavingsNote.Kind) -> String {
    switch kind {
    case .goal: MoneyAccessibilityID.expenseFormSavingsNoteGoal
    case .oneOff: MoneyAccessibilityID.expenseFormSavingsNoteOneOff
    case .noOneOff: MoneyAccessibilityID.expenseFormSavingsNoteNoOneOff
    case .available: MoneyAccessibilityID.expenseFormSavingsNoteAvailable
    }
  }
}

/// One of the notes under "Pay part from savings", with which rule it states.
struct SavingsNote: Hashable {
  enum Kind: Hashable {
    case goal
    case oneOff
    case noOneOff
    case available
  }

  let kind: Kind
  let text: String

  init(_ kind: Kind, _ text: String) {
    self.kind = kind
    self.text = text
  }
}
