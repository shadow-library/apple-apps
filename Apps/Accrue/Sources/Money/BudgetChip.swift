import AccrueCore
import Foundation
import ShadowDesignSystem
import ShadowStore
import SwiftUI

struct BudgetChoice: Hashable, Identifiable, Sendable {
  let id: UUID
  let name: String
  let currency: CurrencyCode
}

/// The budget chip of the expense and subscription forms: the budget the assignment rule picks, and the owner's override of it. An override the form
/// opened with that names a budget no longer live stays as it was unless the owner picks again, so opening and saving never rewrites it.
struct BudgetPick: Equatable, Sendable {
  private(set) var budgets: Budgets
  var override: UUID?
  let spending: BudgetAssignment.Spending
  private let opening: UUID?
  private let stored: UUID?

  init(budgets: Budgets, stored: UUID?, spending: BudgetAssignment.Spending) {
    self.budgets = budgets
    self.spending = spending
    self.stored = stored
    let shown = stored.flatMap { budgets.budget($0)?.id }
    override = shown
    opening = shown
  }

  var isMoved: Bool { override != opening }

  /// What the record's override field is saved as.
  var written: UUID? { isMoved ? override : stored }

  /// The override to check is still live inside the write; nil when the owner left it as it was or chose the automatic budget.
  var movedOverride: UUID? { isMoved ? override : nil }

  /// The budgets in `currency` whose period holds `date`, and the chosen one even when it no longer does.
  func choices(currency: CurrencyCode, on date: LocalDate) -> [BudgetChoice] {
    budgets.live.filter { $0.id == override || ($0.currency == currency && $0.covers(date)) }.map {
      BudgetChoice(id: $0.id, name: BudgetCopy.name(of: $0), currency: $0.currency)
    }
  }

  func assignment(currency: CurrencyCode, on date: LocalDate) -> BudgetAssignment? {
    BudgetAssignment.assign(currency: currency, occurredOn: date, spending: spending, override: override, among: budgets)
  }

  func automatic(currency: CurrencyCode, on date: LocalDate) -> BudgetAssignment? {
    BudgetAssignment.assign(currency: currency, occurredOn: date, spending: spending, among: budgets)
  }

  func name(of id: UUID) -> String {
    budgets.budget(id).map(BudgetCopy.name(of:)) ?? BudgetCopy.deleted
  }

  /// The chip's footer: where it counts and why, or that the chosen budget does not hold the date.
  func explanation(currency: CurrencyCode, on date: LocalDate, locale: Locale) -> String {
    reason(currency: currency, on: date, locale: locale).text
  }

  /// `explanation` with which case it is: no budget at all, a chosen budget that doesn't take the expense, or the assignment's own reason.
  func reason(currency: CurrencyCode, on date: LocalDate, locale: Locale) -> BudgetChipReason {
    guard let assignment = assignment(currency: currency, on: date) else { return BudgetChipReason(kind: .missing, text: BudgetCopy.missingBudget(currency)) }
    guard let override, override != assignment.budget else {
      return BudgetChipReason(kind: .assigned(assignment.reason), text: BudgetCopy.reason(assignment.reason, currency: currency))
    }
    let counted = name(of: assignment.budget)
    guard budgets.budget(override)?.currency == currency else {
      let text = String(localized: "\(name(of: override)) isn’t in \(currency.code), so this counts in \(counted).", table: "Money")
      return BudgetChipReason(kind: .notCovering, text: text)
    }
    let day = MoneyDates.text(date, locale: locale)
    return BudgetChipReason(
      kind: .notCovering, text: String(localized: "\(name(of: override)) doesn’t cover \(day), so this counts in \(counted).", table: "Money"))
  }

  /// After a write refused a budget deleted elsewhere: the live budgets read again and the automatic budget chosen.
  mutating func refresh(_ budgets: Budgets) {
    self.budgets = budgets
    override = nil
  }

  /// Refuses an override naming a budget deleted since the form opened, inside the write that would save it.
  nonisolated static func requireLive(_ id: UUID?, in transaction: borrowing WriteTransaction) throws(FinanceError) {
    guard let id else { return }
    guard try Budgets.live(in: transaction).budget(id) != nil else { throw .budgetAbsent(id) }
  }

  static func isAbsentBudget(_ error: any Error) -> Bool {
    guard case .budgetAbsent? = BudgetCopy.financeError(error) else { return false }
    return true
  }
}

/// The chip as a form section: where the expense counts and why, with a picker once more than one budget could take it.
struct BudgetChipSection: View {
  @Binding var pick: BudgetPick
  let currency: CurrencyCode
  let date: LocalDate
  var footnote: Text?
  @Environment(\.locale) private var locale

  var body: some View {
    let choices = pick.choices(currency: currency, on: date)
    let automatic = pick.automatic(currency: currency, on: date).map { pick.name(of: $0.budget) }
    Section {
      if choices.count > 1 || pick.override != nil {
        Picker(selection: $pick.override) {
          if let automatic {
            Text("Automatic: \(automatic)", tableName: "Money").tag(UUID?.none)
          } else {
            Text("Automatic", tableName: "Money").tag(UUID?.none)
          }
          ForEach(choices) { choice in Text(verbatim: "\(choice.name) · \(choice.currency.code)").tag(Optional(choice.id)) }
        } label: {
          Text("Budget", tableName: "Money")
        }
        .pickerStyle(.menu)
        .accessibilityIdentifier(MoneyAccessibilityID.budgetChipPicker)
      } else {
        LabeledContent {
          Group {
            if let automatic { Text(verbatim: automatic) } else { Text("None", tableName: "Money") }
          }
          .foregroundStyle(ShadowColor.textSecondary)
        } label: {
          Text("Budget", tableName: "Money")
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier(MoneyAccessibilityID.budgetChipOnly)
      }
    } footer: {
      VStack(alignment: .leading, spacing: Spacing.space1) {
        let reason = pick.reason(currency: currency, on: date, locale: locale)
        ShadowSectionFooter(Text(verbatim: reason.text)).accessibilityIdentifier(Self.identifier(of: reason.kind))
        if let footnote { ShadowSectionFooter(footnote) }
      }
    }
  }

  private static func identifier(of kind: BudgetChipReason.Kind) -> String {
    switch kind {
    case .notCovering: MoneyAccessibilityID.budgetChipReasonNotCovering
    case .assigned(.expenseOverride): MoneyAccessibilityID.budgetChipReasonChosen
    case .assigned(.subscriptionOverride): MoneyAccessibilityID.budgetChipReasonSubscription
    case .assigned(.trip): MoneyAccessibilityID.budgetChipReasonTrip
    case .assigned(.monthly): MoneyAccessibilityID.budgetChipReasonMonthly
    case .missing: MoneyAccessibilityID.budgetChipReasonMissing
    }
  }
}

/// The chip's footer line and which of its cases it states.
struct BudgetChipReason: Equatable {
  enum Kind: Equatable {
    case missing
    case notCovering
    case assigned(BudgetAssignment.Reason)
  }

  let kind: Kind
  let text: String
}
