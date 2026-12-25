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
          if listing.rows.items.isEmpty {
            ExpenseListEmpty(list: list, hasExpenses: listing.hasExpenses)
          } else {
            ExpenseSummaryView(listing: listing)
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
        if isRoot, bankMessagesEnabled, !list.context.isDemo {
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
      if isRoot, navigator?.layout != .tabs {
        ToolbarItem {
          NavigationLink(value: AccrueRoute.money(.newExpense)) {
            Label(title: { Text("Add Expense", tableName: "Money") }, icon: { Image(systemName: "plus") })
          }
          .shadowBarItem()
          .accessibilityIdentifier(MoneyAccessibilityID.expensesAdd)
        }
      }
    }
    .sheet(isPresented: $isEditingFilters) {
      if let options = list.options.state.value, let today = list.today {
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
    .sectionTask { [list] in await list.run() }
  }

  private static var searchPlacement: SearchFieldPlacement {
    #if os(iOS)
      .navigationBarDrawer(displayMode: .always)
    #else
      .automatic
    #endif
  }

  private var menu: some View {
    Menu {
      menuContent.shadowMenuContent()
    } label: {
      Label(title: { Text("More", tableName: "Money") }, icon: { Image(systemName: "ellipsis") })
    }
    .accessibilityIdentifier(MoneyAccessibilityID.expensesMenu)
  }

  @ViewBuilder
  private var menuContent: some View {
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
      if !list.context.isDemo {
        Divider()
        Button {
          navigator?.push(.settings(.importExpenses))
        } label: {
          Label(title: { Text("Import Expenses…", tableName: "Money") }, icon: { Image(systemName: "square.and.arrow.down") })
        }
        .accessibilityIdentifier(MoneyAccessibilityID.expensesMenuImport)
      }
    }
  }
}

/// The Filters button, the way to clear several at once, and a removable chip for each filter, in one row that scrolls sideways.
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
        if chips.count > 1 {
          Button {
            list.clearFilters()
          } label: {
            Text("Clear Filters", tableName: "Money").frame(minHeight: ShadowMetrics.tapTarget).contentShape(Rectangle())
          }
          .accessibilityIdentifier(MoneyAccessibilityID.expensesClearFilters)
        }
        ForEach(chips) { chip in
          ShadowTag(Text(verbatim: chip.title), identifier: chip.identifier, removeLabel: Text("Remove the filter \(chip.title)", tableName: "Money")) {
            list.remove(chip.key)
          }
        }
      }
      .padding(.vertical, Spacing.space1)
    }
  }
}

/// How many expenses match and each currency's total as spent.
private struct ExpenseSummaryView: View {
  let listing: ExpenseListing
  @Environment(\.locale) private var locale

  var body: some View {
    let summary = listing.summary
    VStack(alignment: .leading, spacing: Spacing.space1) {
      Text(verbatim: ExpenseSectionCopy.summary(summary, locale: locale))
        .shadowFont(.subheadline).monospacedDigit().foregroundStyle(ShadowColor.textPrimary).fixedSize(horizontal: false, vertical: true)
        .accessibilityIdentifier(MoneyAccessibilityID.expensesSummary)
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
      ExpenseRowList(rows: section.rows, context: context, locale: locale, date: isDay ? .hidden : .full)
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
