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
      ExpenseListEmpty(list: list, isPeriod: true)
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
        let content = ExpenseRowContent(row, categoryName: { MoneyLabels.categoryName($0) }, locale: locale)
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
        NavigationStack { RefundSheet(expense: refunding, context: context, locale: locale) }.shadowSheetStyle(.form)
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

/// What to say when nothing matches: the search, the filters, or an empty range.
struct ExpenseListEmpty: View {
  let list: ExpenseListModel
  /// The overview's list, whose currency is what it is of and no filter to clear.
  var isPeriod = false

  var body: some View {
    VStack(alignment: .leading, spacing: Spacing.space2) {
      Text(verbatim: title).shadowFont(.subheadline).foregroundStyle(ShadowColor.textPrimary)
      MoneyProse(message)
      if isPeriod {
        EmptyView()
      } else if !isFiltered {
        NavigationLink(value: AccrueRoute.money(.newExpense)) { Text("Add Expense", tableName: "Money") }
          .accessibilityIdentifier(MoneyAccessibilityID.expensesAddEmpty)
      } else {
        Button {
          list.clearFilters()
        } label: {
          Text("Clear Filters", tableName: "Money")
        }
        .accessibilityIdentifier(MoneyAccessibilityID.expensesClearEmpty)
      }
    }
  }

  private var isFiltered: Bool { !isPeriod && !list.filter.narrowsOnlyByDate }

  private var title: String {
    if !list.search.isEmpty { return String(localized: "Nothing matches “\(list.search)”", table: "Money") }
    if isFiltered { return String(localized: "No expenses match these filters", table: "Money") }
    return String(localized: "No expenses in this range", table: "Money")
  }

  private var message: Text {
    if !list.search.isEmpty { return Text("Try a shorter word, or widen the range.", tableName: "Money") }
    if isFiltered { return Text("Remove a filter or two to see more.", tableName: "Money") }
    return Text("Add one when you spend something. Ten seconds is the whole cost.", tableName: "Money")
  }
}
