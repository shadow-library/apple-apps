import AccrueCore
import Foundation
import ShadowDesignSystem
import SwiftUI

/// The Money screen's first page of expenses and what to say when there are none.
struct ExpenseRows: View {
  let listing: ExpenseListing
  let list: ExpenseListModel
  let locale: Locale

  var body: some View {
    if listing.rows.items.isEmpty {
      ExpensePeriodEmpty(hasExpenses: listing.hasExpenses)
    } else {
      ExpenseRowList(rows: listing.rows.items, context: list.context, locale: locale, date: .withoutYear)
      ExpenseListFooter(listing: listing, list: list, offersMore: false)
    }
  }
}

/// Expense rows, each opening the expense's detail, with the refund offered from a row's menu.
struct ExpenseRowList: View {
  let rows: [ExpenseRow]
  let context: AccrueScreenContext
  let locale: Locale
  var date = ExpenseRowDate.full
  @State private var refunding: ExpenseRecord?
  @Environment(\.dynamicTypeSize) private var dynamicTypeSize

  var body: some View {
    VStack(spacing: Spacing.space2) {
      ForEach(rows, id: \.expense.id) { row in
        let content = ExpenseRowContent(row, locale: locale)
        let key = row.expense.id
        let link = NavigationLink(value: AccrueRoute.money(.expense(row.expense.id))) { ExpenseRowView(content: content, date: date) }
          .buttonStyle(.plain)
          .accessibilityLabel(Text(verbatim: content.spoken))
          .accessibilityIdentifier(MoneyAccessibilityID.expenseRow(key))
        if row.expense.amountMinor > 0 {
          link.contextMenu {
            Button {
              refunding = row.expense
            } label: {
              Label(title: { Text("Refund", tableName: "Money") }, icon: { Image(systemName: "arrow.uturn.backward") })
            }
            .shadowMenuContent()
            .accessibilityIdentifier(MoneyAccessibilityID.expenseRowRefund(key))
          }
        } else {
          link
        }
        if dynamicTypeSize.isAccessibilitySize && row.expense.id != rows.last?.expense.id { Divider() }
      }
    }
    .sheet(isPresented: Binding(get: { refunding != nil }, set: { if !$0 { refunding = nil } })) {
      if let refunding {
        NavigationStack { RefundSheet(expense: refunding, context: context, locale: locale) }.shadowSheetStyle(.partial)
      }
    }
  }
}

/// How many of the matching expenses show, and, on the full list, the way to the next page.
struct ExpenseListFooter: View {
  let listing: ExpenseListing
  let list: ExpenseListModel
  let offersMore: Bool

  var body: some View {
    HStack {
      Text("Showing \(listing.rows.items.count) of \(listing.rows.total)", tableName: "Money")
        .shadowFont(.footnote).foregroundStyle(ShadowColor.textSecondary)
        .accessibilityIdentifier(MoneyAccessibilityID.expensesCount)
      Spacer()
      if offersMore && listing.rows.hasMore {
        Button {
          list.showMore()
        } label: {
          Text("Show More", tableName: "Money")
        }
        .accessibilityIdentifier(MoneyAccessibilityID.expensesShowMore)
      }
    }
  }
}

private struct ExpensePeriodEmpty: View {
  let hasExpenses: Bool

  var body: some View {
    VStack(alignment: .leading, spacing: Spacing.space2) {
      Text(verbatim: hasExpenses ? ExpenseEmptyCopy.inRange : ExpenseEmptyCopy.never).shadowFont(.subheadline).foregroundStyle(ShadowColor.textPrimary)
      MoneyProse(Text(verbatim: ExpenseEmptyCopy.invitation))
    }
  }
}

struct ExpenseListEmpty: View {
  let list: ExpenseListModel
  let hasExpenses: Bool

  var body: some View {
    if !hasExpenses {
      empty(ExpenseEmptyCopy.never, systemImage: "banknote", message: ExpenseEmptyCopy.invitation) { add }
    } else if !list.search.isEmpty {
      empty(
        String(localized: "Nothing matches “\(list.search)”", table: "Money"), systemImage: "magnifyingglass",
        message: isFiltered
          ? String(localized: "Try a shorter word, or remove a filter.", table: "Money") : String(localized: "Try a shorter word, or widen the range.", table: "Money")
      ) {
        if isFiltered { clear }
      }
    } else if isFiltered {
      empty(
        String(localized: "No expenses match these filters", table: "Money"), systemImage: "line.3.horizontal.decrease",
        message: String(localized: "Remove a filter or two to see more.", table: "Money")
      ) { clear }
    } else {
      empty(ExpenseEmptyCopy.inRange, systemImage: "calendar", message: ExpenseEmptyCopy.invitation) { add }
    }
  }

  private var isFiltered: Bool { !list.filter.narrowsOnlyByDate }

  private func empty(_ title: String, systemImage: String, message: String, @ViewBuilder actions: () -> some View) -> some View {
    ShadowContentUnavailable(
      Text(verbatim: title), systemImage: systemImage, message: Text(verbatim: message), identifier: MoneyAccessibilityID.expensesEmpty, actions: actions
    )
    .frame(maxWidth: .infinity)
    .padding(.vertical, Spacing.space6)
  }

  private var add: some View {
    NavigationLink(value: AccrueRoute.money(.newExpense)) { Text("Add Expense", tableName: "Money") }
      .accessibilityIdentifier(MoneyAccessibilityID.expensesAddEmpty)
  }

  private var clear: some View {
    Button {
      list.clearFilters()
    } label: {
      Text("Clear Filters", tableName: "Money")
    }
    .accessibilityIdentifier(MoneyAccessibilityID.expensesClearEmpty)
  }
}

private enum ExpenseEmptyCopy {
  static var never: String { String(localized: "No expenses yet", table: "Money") }
  static var inRange: String { String(localized: "No expenses in this range", table: "Money") }
  static var invitation: String { String(localized: "Add one when you spend something. Ten seconds is the whole cost.", table: "Money") }
}
