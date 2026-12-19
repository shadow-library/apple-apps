import AccrueCore
import Foundation
import ShadowAppShell
import ShadowDesignSystem
import SwiftUI

/// Every expense the filters and the search admit, sorted and paged by AccrueCore, under a header per day (or per currency when sorted by size).
struct ExpensesView: View {
  @State private var list: ExpenseListModel
  @State private var isEditingFilters = false
  @Environment(\.locale) private var locale
  @Environment(AccrueNavigator.self) private var navigator: AccrueNavigator?
  private let isRoot: Bool
  #if os(iOS) && SHADOW_ACCRUE_BANK_MESSAGES
    @AppStorage(BankMessagePilot.preference, store: AccrueDeviceDefaults.suite) private var bankMessagesEnabled = false
    @State private var importingBankMessage = false
  #endif

  /// Every expense as a section's root screen; with a scope, a list pushed from what it narrows.
  init(scope: ExpenseListScope? = nil, context: AccrueScreenContext) {
    isRoot = scope == nil
    _list = State(initialValue: ExpenseListModel(context: context, scope: scope ?? ExpenseListScope()))
  }

  var body: some View {
    @Bindable var list = list
    ScrollView {
      VStack(alignment: .leading, spacing: Spacing.space4) {
        ExpenseFilterBar(list: list, isEditingFilters: $isEditingFilters)
        MoneyLoadState(list.listing.state) { listing in
          ExpenseSummaryView(listing: listing, list: list)
          if listing.rows.items.isEmpty {
            ExpenseListEmpty(list: list)
          } else {
            ForEach(listing.sections) { section in
              ExpenseSectionView(section: section, context: list.context)
            }
            ExpenseListFooter(listing: listing, list: list, offersMore: true)
          }
        }
      }
      .padding(Spacing.space4)
      .frame(maxWidth: ShadowMetrics.readableWidth)
      .frame(maxWidth: .infinity)
    }
    .navigationTitle(Text(AccrueDestination.expenses.title))
    .searchable(text: $list.search, placement: Self.searchPlacement, prompt: Text("Search notes and merchants", tableName: "Money"))
    .toolbar {
      #if os(iOS) && SHADOW_ACCRUE_BANK_MESSAGES
        if isRoot, bankMessagesEnabled, !list.context.isDemo, hasCurrency {
          ToolbarItem {
            Button {
              importingBankMessage = true
            } label: {
              Label(title: { Text("Import Bank Message", tableName: "Money") }, icon: { Image(systemName: "text.bubble") })
            }
            .shadowBarItem()
            .accessibilityIdentifier(MoneyAccessibilityID.bankMessageOpen)
          }
        }
      #endif
      ToolbarItem { menu.shadowBarItem() }
      if isRoot {
        ToolbarItem {
          NavigationLink(value: AccrueRoute.money(.newExpense)) {
            Label(title: { Text("Add Expense", tableName: "Money") }, icon: { Image(systemName: "plus") })
          }
          .disabled(!hasCurrency)
          .shadowBarItem()
          .accessibilityIdentifier(MoneyAccessibilityID.expensesAdd)
        }
      }
    }
    .sheet(isPresented: $isEditingFilters) {
      if let options = list.options.state.value ?? nil, let today = list.today {
        NavigationStack {
          ExpenseFiltersSheet(filter: list.filter, options: options, today: today, locale: locale) { list.filter = $0 }
        }
        .shadowSheetStyle(.form)
      }
    }
    #if os(iOS) && SHADOW_ACCRUE_BANK_MESSAGES
      .sheet(isPresented: $importingBankMessage) { BankMessageImportSheet(context: list.context) }
      .onChange(of: bankMessagesEnabled) { _, enabled in
        if !enabled { importingBankMessage = false }
      }
    #endif
    .shadowScreen(isRoot ? .root : .pushed)
    .task { await list.run() }
  }

  private static var searchPlacement: SearchFieldPlacement {
    #if os(iOS)
      .navigationBarDrawer(displayMode: .always)
    #else
      .automatic
    #endif
  }

  private var hasCurrency: Bool { (list.options.state.value ?? nil) != nil }

  private var menu: some View {
    Menu {
      ForEach(ExpenseSort.allCases, id: \.self) { sort in
        ShadowMenuChoice(isSelected: list.sort == sort, identifier: MoneyAccessibilityID.expensesSort(sort.rawValue)) {
          list.sort = sort
        } title: {
          Text(verbatim: ExpenseFilterCopy.sort(sort))
        }
      }
      if isRoot {
        Divider()
        ForEach([AccrueDestination.categories, .presets]) { destination in
          Button {
            navigator?.push(.destination(destination))
          } label: {
            Label(title: { Text(destination.title) }, icon: { Image(systemName: destination.systemImage) })
          }
          .accessibilityIdentifier(MoneyAccessibilityID.expensesMenuLink(destination.rawValue))
        }
      }
    } label: {
      Label(title: { Text("More", tableName: "Money") }, icon: { Image(systemName: "ellipsis") })
    }
    .accessibilityIdentifier(MoneyAccessibilityID.expensesMenu)
  }
}

/// The Filters button and a removable chip for each filter, in one row that scrolls sideways.
private struct ExpenseFilterBar: View {
  let list: ExpenseListModel
  @Binding var isEditingFilters: Bool
  @Environment(\.locale) private var locale

  var body: some View {
    let chips = list.chips(locale: locale)
    ScrollView(.horizontal, showsIndicators: false) {
      HStack(spacing: Spacing.space2) {
        ShadowTag(Text("Filters", tableName: "Money"), systemImage: "line.3.horizontal.decrease", identifier: MoneyAccessibilityID.expensesFilters) {
          isEditingFilters = true
        }
        .disabled(list.options.state.value == nil)
        ForEach(chips) { chip in
          ShadowTag(Text(verbatim: chip.title), identifier: chip.identifier, removeLabel: Text("Remove the filter \(chip.title)", tableName: "Money")) {
            list.remove(chip.key)
          }
        }
        if chips.count > 1 {
          Button {
            list.clearFilters()
          } label: {
            Text("Clear Filters", tableName: "Money")
          }
          .accessibilityIdentifier(MoneyAccessibilityID.expensesClearFilters)
        }
      }
      .padding(.vertical, Spacing.space1)
    }
  }
}

/// How many expenses match and each currency's total as spent, with all of it in the home currency only when the owner asks.
private struct ExpenseSummaryView: View {
  let listing: ExpenseListing
  @Bindable var list: ExpenseListModel
  @Environment(\.locale) private var locale

  var body: some View {
    let summary = listing.summary
    VStack(alignment: .leading, spacing: Spacing.space1) {
      Text(verbatim: ExpenseSectionCopy.summary(summary, locale: locale))
        .shadowFont(.subheadline).monospacedDigit().foregroundStyle(ShadowColor.textPrimary).fixedSize(horizontal: false, vertical: true)
        .accessibilityIdentifier(MoneyAccessibilityID.expensesSummary)
      if let home = listing.home, let inHome = summary.inHome, summary.currencies.contains(where: { $0.currency != home }) {
        Toggle(isOn: $list.showsHomeTotal) { Text("Show total in \(home.code)", tableName: "Money") }
          .shadowFont(.footnote)
          .accessibilityIdentifier(MoneyAccessibilityID.expensesSummaryHomeToggle)
        if list.showsHomeTotal {
          Text(verbatim: String(localized: "≈ \(MoneyText.formatted(inHome.totalMinor, home, locale: locale))", table: "Money"))
            .shadowFont(.headline).monospacedDigit().foregroundStyle(ShadowColor.textPrimary)
            .accessibilityIdentifier(MoneyAccessibilityID.expensesSummaryHomeTotal)
          if let note = MoneyNotes.pending(inHome.pending) {
            Text(verbatim: note).shadowFont(.caption).foregroundStyle(ShadowColor.warningText).fixedSize(horizontal: false, vertical: true)
              .accessibilityIdentifier(MoneyAccessibilityID.expensesPendingNote)
          }
        }
      }
    }
    .frame(maxWidth: .infinity, alignment: .leading)
    .shadowCard()
    .accessibilityElement(children: .contain)
  }
}

/// A day's or a currency's rows under a header with its totals per currency, as spent.
private struct ExpenseSectionView: View {
  let section: ExpenseSection
  let context: AccrueScreenContext
  @Environment(\.locale) private var locale

  var body: some View {
    VStack(alignment: .leading, spacing: Spacing.space1) {
      ViewThatFits(in: .horizontal) {
        HStack(alignment: .firstTextBaseline, spacing: Spacing.space2) {
          title
          Spacer(minLength: Spacing.space2)
          totals
        }
        VStack(alignment: .leading, spacing: Spacing.space05) {
          title
          totals
        }
      }
      .accessibilityElement(children: .combine)
      .accessibilityAddTraits(.isHeader)
      .accessibilityIdentifier(MoneyAccessibilityID.expensesSection(ExpenseSectionCopy.stableKey(section.key)))
      ExpenseRowList(rows: section.rows, context: context, locale: locale, showsDate: !isDay)
    }
  }

  private var isDay: Bool {
    guard case .day = section.key else { return false }
    return true
  }

  private var title: some View {
    Text(verbatim: ExpenseSectionCopy.title(section.key, locale: locale)).shadowFont(.headline).foregroundStyle(ShadowColor.textPrimary)
  }

  private var totals: some View {
    Text(verbatim: ExpenseSectionCopy.totals(section.totals, locale: locale)).shadowFont(.subheadline).monospacedDigit().foregroundStyle(ShadowColor.textSecondary)
  }
}

enum ExpenseSectionCopy {
  static func title(_ key: ExpenseSection.Key, locale: Locale) -> String {
    switch key {
    case .day(let day): MoneyDates.text(day, locale: locale)
    case .currency(let currency): MoneyText.currencyName(currency, locale: locale)
    }
  }

  static func stableKey(_ key: ExpenseSection.Key) -> String {
    switch key {
    case .day(let day): day.isoString
    case .currency(let currency): currency.code
    }
  }

  /// Each currency's total as spent, never added across currencies.
  static func totals(_ totals: [CurrencyTotal], locale: Locale) -> String {
    totals.map { MoneyText.formatted($0.totalMinor, $0.currency, locale: locale) }.joined(separator: " · ")
  }

  static func summary(_ summary: ExpenseSummary, locale: Locale) -> String {
    let count = String(localized: "\(summary.count) expenses", table: "Money")
    guard !summary.currencies.isEmpty else { return count }
    return [count, totals(summary.currencies, locale: locale)].joined(separator: " · ")
  }
}
