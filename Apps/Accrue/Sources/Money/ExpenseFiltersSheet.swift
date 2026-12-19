import AccrueCore
import Foundation
import ShadowDesignSystem
import SwiftUI

/// Every filter of the full expense list at once, applied only when the owner says so.
struct ExpenseFiltersSheet: View {
  @State private var draft: ExpenseFiltersDraft
  let apply: (ExpenseFilter) -> Void
  @Environment(\.dismiss) private var dismiss
  @Environment(\.locale) private var locale

  init(filter: ExpenseFilter, options: ExpenseFilterOptions, today: LocalDate, locale: Locale, apply: @escaping (ExpenseFilter) -> Void) {
    _draft = State(initialValue: ExpenseFiltersDraft(filter, options: options, today: today, locale: locale))
    self.apply = apply
  }

  var body: some View {
    Form {
      datesSection
      if !draft.options.currencies.isEmpty {
        Section {
          ForEach(draft.options.currencies, id: \.self) { currency in
            toggle(
              MoneyText.currencyName(currency, locale: locale), isOn: draft.currencies.contains(currency),
              identifier: MoneyAccessibilityID.expenseFiltersCurrency(currency.code)
            ) {
              draft.toggle(currency)
            }
          }
        } header: {
          Text("Currencies", tableName: "Money").foregroundStyle(ShadowColor.textSecondary)
        }
      }
      Section {
        ForEach(draft.options.budgets) { budget in
          toggle(BudgetCopy.name(of: budget), isOn: draft.budgets.contains(budget.id), identifier: MoneyAccessibilityID.expenseFiltersBudget(budget.id)) {
            draft.toggle(budget: budget.id)
          }
        }
      } header: {
        Text("Budgets", tableName: "Money").foregroundStyle(ShadowColor.textSecondary)
      } footer: {
        Text("An expense counts in one budget: the one you chose, a trip covering it, the monthly budget of its currency, or Home.", tableName: "Money").foregroundStyle(
          ShadowColor.textSecondary)
      }
      if !draft.options.categories.isEmpty {
        Section {
          ForEach(draft.options.categories, id: \.key) { entry in
            toggle(
              MoneyLabels.categoryName(entry.key, label: entry.label), isOn: draft.categories.contains(entry.key),
              identifier: MoneyAccessibilityID.expenseFiltersCategory(entry.key.key)
            ) {
              draft.toggle(entry.key)
            }
          }
        } header: {
          Text("Categories", tableName: "Money").foregroundStyle(ShadowColor.textSecondary)
        }
      }
      amountSection
      Section {
        ForEach(ExpenseKind.allCases, id: \.self) { kind in
          toggle(ExpenseFilterCopy.kind(kind), isOn: draft.kinds.contains(kind), identifier: MoneyAccessibilityID.expenseFiltersKind(kind.rawValue)) {
            draft.toggle(kind)
          }
        }
      } header: {
        Text("Kind", tableName: "Money").foregroundStyle(ShadowColor.textSecondary)
      }
      Section {
        Button(role: .destructive) {
          draft.reset()
        } label: {
          Text("Clear Filters", tableName: "Money")
        }
        .accessibilityIdentifier(MoneyAccessibilityID.expenseFiltersReset)
      }
    }
    .formStyle(.grouped)
    .navigationTitle(Text("Filters", tableName: "Money"))
    .toolbar {
      ToolbarItem(placement: .cancellationAction) {
        Button {
          dismiss()
        } label: {
          Text("Cancel", tableName: "Money")
        }
        .keyboardShortcut(.cancelAction)
        .accessibilityIdentifier(MoneyAccessibilityID.expenseFiltersCancel)
      }
      ToolbarItem(placement: .confirmationAction) {
        Button {
          guard let filter = draft.filter else { return }
          apply(filter)
          dismiss()
        } label: {
          Text("Apply", tableName: "Money")
        }
        .disabled(!draft.canApply)
        .keyboardShortcut(.defaultAction)
        .accessibilityIdentifier(MoneyAccessibilityID.expenseFiltersApply)
      }
    }
  }

  private var datesSection: some View {
    Section {
      Picker(selection: $draft.dateChoice) {
        ForEach(draft.dateChoices, id: \.self) { choice in Text(verbatim: Self.title(of: choice)).tag(choice) }
      } label: {
        Text("Dates", tableName: "Money")
      }
      .accessibilityIdentifier(MoneyAccessibilityID.expenseFiltersDates)
      switch draft.dateChoice {
      case .any, .thisMonth:
        EmptyView()
      case .month:
        Picker(selection: $draft.month) {
          ForEach(draft.options.months, id: \.self) { month in Text(verbatim: MoneyDates.month(month.start, locale: locale)).tag(Optional(month)) }
        } label: {
          Text("Month", tableName: "Money")
        }
        .accessibilityIdentifier(MoneyAccessibilityID.expenseFiltersMonth)
      case .trip:
        Picker(selection: $draft.trip) {
          ForEach(draft.options.trips) { trip in Text(verbatim: Self.tripTitle(trip, locale: locale)).tag(Optional(trip.id)) }
        } label: {
          Text("Trip", tableName: "Money")
        }
        .accessibilityIdentifier(MoneyAccessibilityID.expenseFiltersTrip)
      case .range:
        LocalDatePicker(title: Text("First day", tableName: "Money"), identifier: MoneyAccessibilityID.expenseFiltersFrom, date: $draft.from, earliest: nil, latest: nil)
        LocalDatePicker(
          title: Text("Last day", tableName: "Money"), identifier: MoneyAccessibilityID.expenseFiltersThrough, date: $draft.through, earliest: draft.from, latest: nil)
        if let issue = draft.datesIssue { ShadowValidationMessage(Text(verbatim: issue), identifier: MoneyAccessibilityID.expenseFiltersDatesIssue) }
      }
    } header: {
      Text("Dates", tableName: "Money").foregroundStyle(ShadowColor.textSecondary)
    }
  }

  private var amountSection: some View {
    Section {
      Picker(selection: $draft.amountComparison) {
        ForEach(ExpenseAmountBound.Comparison.allCases, id: \.self) { comparison in Text(verbatim: ExpenseFilterCopy.comparison(comparison)).tag(comparison) }
      } label: {
        Text("Compare", tableName: "Money")
      }
      .pickerStyle(.segmented)
      .accessibilityIdentifier(MoneyAccessibilityID.expenseFiltersAmountComparison)
      Picker(selection: $draft.amountCurrency) {
        ForEach(draft.amountCurrencies, id: \.self) { code in Text(verbatim: MoneyText.currencyName(code, locale: locale)).tag(code) }
      } label: {
        Text("Currency", tableName: "Money")
      }
      .accessibilityIdentifier(MoneyAccessibilityID.expenseFiltersAmountCurrency)
      MoneyAmountField(
        text: $draft.amountText, currency: draft.amountCurrency, issue: draft.amountIssue, identifier: MoneyAccessibilityID.expenseFiltersAmount,
        issueIdentifier: MoneyAccessibilityID.expenseFiltersAmountIssue)
    } header: {
      Text("Amount", tableName: "Money").foregroundStyle(ShadowColor.textSecondary)
    } footer: {
      Text("Only expenses in this currency are compared. Leave the amount empty to list every amount.", tableName: "Money").foregroundStyle(ShadowColor.textSecondary)
    }
  }

  private func toggle(_ title: String, isOn: Bool, identifier: String, action: @escaping () -> Void) -> some View {
    Toggle(isOn: Binding(get: { isOn }, set: { if $0 != isOn { action() } })) { Text(verbatim: title) }
      .accessibilityIdentifier(identifier)
  }

  static func title(of choice: ExpenseFiltersDraft.DateChoice) -> String {
    switch choice {
    case .any: String(localized: "All dates", table: "Money")
    case .thisMonth: String(localized: "This month", table: "Money")
    case .month: String(localized: "A month", table: "Money")
    case .trip: String(localized: "A trip", table: "Money")
    case .range: String(localized: "Days I pick", table: "Money")
    }
  }

  private static func tripTitle(_ trip: LiveBudget, locale: Locale) -> String {
    guard case .trip(let from, let through) = trip.record.period else { return BudgetCopy.name(of: trip) }
    return "\(BudgetCopy.name(of: trip)) · \(BudgetCopy.dates(from, through, locale: locale))"
  }
}
