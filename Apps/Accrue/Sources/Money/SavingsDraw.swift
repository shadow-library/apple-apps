import AccrueCore
import Foundation
import ShadowAppShell
import ShadowDesignSystem
import ShadowStore
import SwiftUI

/// Savings as they stand, read once when the expense form opens. `ExpenseEdits` checks a draw again inside the write.
nonisolated struct SavingsDrawOptions: Sendable, Equatable {
  let overview: SavingsOverview

  static func load(in transaction: ReadTransaction, today: LocalDate) throws -> SavingsDrawOptions {
    SavingsDrawOptions(overview: try SavingsOverview.make(try SavingsBook.load(from: transaction), today: today))
  }

  func goal(_ id: UUID) -> SavingsGoalRecord? {
    overview.pots.lazy.flatMap(\.goals).first { $0.id == id }
  }

  func share(of goal: UUID) -> GoalShare? {
    overview.pots.lazy.compactMap { $0.allocation.share(of: goal) }.first
  }
}

/// What buying a goal opens the expense form with: what its target still costs, and the part savings hold for it.
nonisolated struct GoalPurchase {
  let prefill: ExpensePrefill
  let fromSavingsMinor: Int64

  init(_ goal: SavingsGoalRecord, share: GoalShare?) {
    let cost = max(0, goal.targetMinor - max(0, share?.drawnMinor ?? 0))
    prefill = ExpensePrefill(
      amountMinor: cost > 0 ? cost : nil, currency: goal.currency, category: MoneyBook.uncategorised ?? MoneyBook.builtInCategories[0], merchant: nil, note: goal.name)
    fromSavingsMinor = min(cost, max(0, share?.shareMinor ?? 0))
  }
}

/// The goal an expense buys and the part of it savings pay, on the expense form of a goal's purchase.
struct SavingsDrawSection: View {
  @Bindable var form: ExpenseForm
  @Environment(\.locale) private var locale

  var body: some View {
    Section {
      if let name = form.goalName {
        LabeledContent {
          Text(verbatim: name).foregroundStyle(ShadowColor.textSecondary)
        } label: {
          Text("Goal", tableName: "Money")
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier(MoneyAccessibilityID.expenseFormGoal)
      }
      if let issue = form.goalIssue { ShadowValidationMessage(Text(verbatim: issue), identifier: MoneyAccessibilityID.expenseFormGoalIssue) }
      MoneyAmountField(
        text: $form.fromSavingsText, currency: form.currency, issue: form.fromSavingsIssue, identifier: MoneyAccessibilityID.expenseFormFromSavings,
        issueIdentifier: MoneyAccessibilityID.expenseFormFromSavingsIssue, label: Text("From savings", tableName: "Money"))
    } header: {
      Text("Pay part from savings", tableName: "Money").foregroundStyle(ShadowColor.textSecondary)
    } footer: {
      VStack(alignment: .leading, spacing: Spacing.space1) {
        ForEach(form.savingsNotes(locale: locale), id: \.self) { note in
          ShadowSectionFooter(Text(verbatim: note.text)).accessibilityIdentifier(Self.identifier(of: note.kind))
        }
      }
    }
  }

  private static func identifier(of kind: SavingsNote.Kind) -> String {
    switch kind {
    case .goal: MoneyAccessibilityID.expenseFormSavingsNoteGoal
    case .available: MoneyAccessibilityID.expenseFormSavingsNoteAvailable
    }
  }
}

/// One of the notes under "Pay part from savings", with which rule it states.
struct SavingsNote: Hashable {
  enum Kind: Hashable {
    case goal
    case available
  }

  let kind: Kind
  let text: String

  init(_ kind: Kind, _ text: String) {
    self.kind = kind
    self.text = text
  }
}
