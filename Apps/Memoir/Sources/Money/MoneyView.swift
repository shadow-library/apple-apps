import Foundation
import MemoirCore
import ShadowAppShell
import ShadowDesignSystem
import SwiftUI

struct MoneyView: View {
  @State private var model: MoneyModel
  @State private var game: MoneyGameModel
  @State private var savings: SavingsModel
  @State private var presets: ExpensePresetsModel
  @State private var logger: ExpensePresetLogger
  @State private var asking: ExpensePresetEntry?
  @Environment(\.locale) private var locale
  @Environment(\.dynamicTypeSize) private var dynamicTypeSize
  @Environment(MemoirModules.self) private var modules: MemoirModules?
  @Environment(MemoirNavigator.self) private var navigator: MemoirNavigator?
  #if os(iOS) && SHADOW_MEMOIR_BANK_MESSAGES
    @AppStorage(BankMessagePilot.preference, store: MemoirDeviceDefaults.suite) private var bankMessagesEnabled = false
    @State private var importingBankMessage = false
  #endif

  init(context: MemoirScreenContext) {
    _model = State(initialValue: MoneyModel(context: context))
    _game = State(initialValue: MoneyGameModel(context: context))
    _savings = State(initialValue: SavingsModel(context: context))
    _presets = State(initialValue: ExpensePresetsModel(context: context))
    _logger = State(initialValue: ExpensePresetLogger(context: context))
  }

  private var showsGame: Bool { modules?.selection.contains(.hero) ?? true }

  var body: some View {
    @Bindable var list = model.list
    MoneyLoadState(model.overview.state) { overview in
      if let overview {
        MoneyLoadState(model.period.state) { period in
          if let period {
            MoneyOverviewContent(
              model: model, game: showsGame ? game : nil, savings: savings.value, presets: MoneyPresets(entries: presets.presets.state.value, logger: logger, outcome: handle),
              overview: overview, period: period)
          } else {
            MoneyNoCurrency()
          }
        }
      } else {
        MoneyNoCurrency()
      }
    }
    .navigationTitle(Text(MemoirDestination.money.title))
    .navigationSubtitle(subtitle)
    .searchable(text: $list.search, prompt: Text("Search notes and merchants", tableName: "Money"))
    .toolbar {
      #if os(iOS) && SHADOW_MEMOIR_BANK_MESSAGES
        if bankMessagesEnabled, !model.context.isDemo, (model.overview.state.value ?? nil) != nil {
          ToolbarItem {
            Button {
              importingBankMessage = true
            } label: {
              Label {
                Text("Import Bank Message", tableName: "Money")
              } icon: {
                Image(systemName: "text.bubble")
              }
            }
            .shadowBarItem()
            .accessibilityIdentifier(MoneyAccessibilityID.bankMessageOpen)
          }
        }
      #endif
      ToolbarItem {
        NavigationLink(value: MemoirRoute.money(.newExpense)) {
          Label(title: { Text("Add Expense", tableName: "Money") }, icon: { Image(systemName: "plus") })
        }
        .disabled(model.overview.state.value == .some(nil))
        .shadowBarItem()
        .accessibilityIdentifier(MoneyAccessibilityID.overviewAddExpense)
      }
    }
    .shadowScreen(.root)
    #if os(iOS) && SHADOW_MEMOIR_BANK_MESSAGES
      .sheet(isPresented: $importingBankMessage) { BankMessageImportSheet(context: model.context) }
      .onChange(of: bankMessagesEnabled) { _, enabled in
        if !enabled { importingBankMessage = false }
      }
    #endif
    .expensePresetQuantitySheet($asking, logger: logger) { navigator?.push(.money(.newExpenseFrom($0))) }
    .task { await model.run() }
    .task { await savings.run() }
    .task { await presets.run() }
    .task(id: showsGame) {
      guard showsGame else { return }
      await game.run()
    }
  }

  private func handle(_ outcome: ExpensePresetTapOutcome) {
    switch outcome {
    case .asksQuantity(let entry): asking = entry
    case .opensForm(let prefill): navigator?.push(.money(.newExpenseFrom(prefill)))
    case .logged, .confirmRelog, .ignored, .failed: return
    }
  }

  private var subtitle: Text {
    guard !dynamicTypeSize.isAccessibilitySize, let period = model.period.state.value ?? nil else { return Text(verbatim: "") }
    let name = MoneyLabels.periodName(period.range, period.period, today: period.today, locale: locale)
    let spent = SpentTotal.all(period.spend, home: period.home).map { $0.text(locale: locale) }.joined(separator: " · ")
    return Text("\(name) · \(spent)", tableName: "Money")
  }
}

/// Before the vault has settings there is no home currency to total in.
private struct MoneyNoCurrency: View {
  var body: some View {
    ShadowContentUnavailable(
      Text("No base currency yet", tableName: "Money"), systemImage: "banknote",
      message: Text("Money totals are kept in your base currency. Choose it in Settings, under Day and money.", tableName: "Money"),
      identifier: MoneyAccessibilityID.overviewNoCurrency
    ) {
      NavigationLink(value: MemoirRoute.destination(.settings)) { Text("Open Settings", tableName: "Money") }
        .buttonStyle(.borderedProminent)
        .accessibilityIdentifier(MoneyAccessibilityID.overviewOpenSettings)
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity)
  }
}

private struct MoneyPresets {
  let entries: [ExpensePresetEntry]?
  let logger: ExpensePresetLogger
  let outcome: (ExpensePresetTapOutcome) -> Void
}

private struct MoneyOverviewContent: View {
  let model: MoneyModel
  let game: MoneyGameModel?
  let savings: SavingsSnapshot?
  let presets: MoneyPresets
  let overview: MoneyOverview
  let period: MoneyPeriod
  @Environment(\.locale) private var locale

  var body: some View {
    let spend = period.spend
    ScrollView {
      VStack(alignment: .leading, spacing: Spacing.space5) {
        if overview.unreadable > 0 {
          ShadowCallout(
            Text("Some money records can’t be read", tableName: "Money"),
            message: Text("They were written by a newer version of Memoir. Update the app to see them.", tableName: "Money"), intent: .warning,
            identifier: MoneyAccessibilityID.overviewUnreadableNote
          )
        }
        PeriodBar(model: model, period: period)
        ShadowStatisticGrid {
          SpentStatistic(model: model, spend: spend, home: period.home)
          if let summary = BudgetSummary(period.budgets) {
            ShadowStatistic(Text("Budgets", tableName: "Money"), value: Text(verbatim: summary.value), caption: Text(verbatim: summary.caption))
              .accessibilityIdentifier(MoneyAccessibilityID.overviewBudgetsSummary)
          }
          ShadowStatistic(
            Text("Subscriptions a month", tableName: "Money"), value: money(overview.subscriptions.monthlyMinor),
            caption: Text(verbatim: MoneyNotes.subscriptions(overview, name: model.subscriptionName, locale: locale))
          )
          .accessibilityIdentifier(MoneyAccessibilityID.overviewSubscriptionsMonthly)
          ShadowStatistic(
            Text("Average day", tableName: "Money"), value: money(spend.averagePerDayMinor),
            caption: Text(verbatim: ([MoneyNotes.daysLogged(spend.daysLogged)] + MoneyNotes.leftOut(spend.spent.pending)).joined(separator: " · "))
          )
          .accessibilityIdentifier(MoneyAccessibilityID.overviewAverageDay)
        }
        ShadowAdaptiveColumns {
          if let entries = presets.entries { PresetsCard(entries: entries, logger: presets.logger, outcome: presets.outcome) }
          if let game { MoneyGameCard(model: game) }
          if let savings {
            GoalsCard(snapshot: savings)
            SavingsCard(snapshot: savings)
          }
          BudgetsRail(model: model, budgets: period.budgets)
          if let trend = model.trend.state.value ?? nil { BudgetTrendCard(model: model, trend: trend) }
          ExpensesCard(list: model.list)
          BreakdownCard(model: model, spend: spend)
          SubscriptionsRail(overview: overview)
        }
      }
      .padding(Spacing.space4)
    }
  }

  private func money(_ minor: Int64) -> Text {
    Text(verbatim: MoneyText.formatted(minor, overview.home, locale: locale)).monospacedDigit()
  }
}

/// The range, and the period of it the figures below are for, stepped back to the earliest expense and forward to today.
private struct PeriodBar: View {
  @Bindable var model: MoneyModel
  let period: MoneyPeriod
  @Environment(\.locale) private var locale

  var body: some View {
    ViewThatFits(in: .horizontal) {
      HStack(spacing: Spacing.space3) {
        picker.fixedSize()
        Spacer(minLength: Spacing.space2)
        stepper
      }
      VStack(alignment: .leading, spacing: Spacing.space2) {
        picker
        stepper
      }
    }
  }

  private var picker: some View {
    Picker(selection: Binding(get: { model.range }, set: { model.select($0) })) {
      ForEach(FinanceRange.allCases, id: \.self) { range in Text(verbatim: MoneyLabels.rangeTitle(range)).tag(range) }
    } label: {
      Text("Range", tableName: "Money")
    }
    .pickerStyle(.segmented)
    .labelsHidden()
    .accessibilityIdentifier(MoneyAccessibilityID.overviewRange)
  }

  private var stepper: some View {
    HStack(spacing: Spacing.space2) {
      Button {
        model.stepBack()
      } label: {
        Label(title: { Text("Previous Period", tableName: "Money") }, icon: { Image(systemName: "chevron.left") }).labelStyle(.iconOnly)
      }
      .disabled(!model.canStepBack)
      .accessibilityIdentifier(MoneyAccessibilityID.overviewPeriodPrevious)
      Text(verbatim: MoneyLabels.periodName(period.range, period.period, today: period.today, locale: locale))
        .shadowFont(.headline).foregroundStyle(ShadowColor.textPrimary).fixedSize(horizontal: false, vertical: true)
        .accessibilityAddTraits(.isHeader)
        .accessibilityIdentifier(MoneyAccessibilityID.overviewPeriodTitle)
      Button {
        model.stepForward()
      } label: {
        Label(title: { Text("Next Period", tableName: "Money") }, icon: { Image(systemName: "chevron.right") }).labelStyle(.iconOnly)
      }
      .disabled(!model.canStepForward)
      .accessibilityIdentifier(MoneyAccessibilityID.overviewPeriodNext)
    }
    .buttonStyle(.bordered)
  }
}

/// One currency's spending in a period, as spent; the home currency's zero when nothing was.
struct SpentTotal: Equatable, Identifiable {
  let currency: CurrencyCode
  let minor: Int64

  var id: String { currency.code }

  func text(locale: Locale) -> String {
    MoneyText.formatted(minor, currency, locale: locale)
  }

  static func all(_ spend: RangeSpend, home: CurrencyCode) -> [SpentTotal] {
    guard !spend.currencies.isEmpty else { return [SpentTotal(currency: home, minor: 0)] }
    return spend.currencies.map { SpentTotal(currency: $0.currency, minor: $0.totalMinor) }
  }
}

/// What a period spent, one exact total per currency, with the whole of it in the home currency on demand.
private struct SpentStatistic: View {
  @Bindable var model: MoneyModel
  let spend: RangeSpend
  let home: CurrencyCode
  @Environment(\.locale) private var locale

  var body: some View {
    VStack(alignment: .leading, spacing: Spacing.space05) {
      Text(verbatim: MoneyLabels.spentTitle(spend)).shadowFont(.footnote).fontWeight(.medium).foregroundStyle(ShadowColor.textSecondary)
      ForEach(SpentTotal.all(spend, home: home)) { total in
        Text(verbatim: total.text(locale: locale))
          .shadowFont(.title).monospacedDigit().foregroundStyle(ShadowColor.textPrimary).lineLimit(1).minimumScaleFactor(0.6)
          .accessibilityIdentifier(MoneyAccessibilityID.overviewSpentTotal(total.currency.code))
      }
      Text(verbatim: MoneyLabels.comparison(spend)).shadowFont(.footnote).foregroundStyle(ShadowColor.textSecondary)
        .accessibilityIdentifier(MoneyAccessibilityID.overviewSpentComparison)
      if spend.currencies.contains(where: { $0.currency != home }) {
        Toggle(isOn: $model.showsSpentInHome) { Text("Show total in \(home.code)", tableName: "Money") }
          .shadowFont(.footnote)
          .accessibilityIdentifier(MoneyAccessibilityID.overviewSpentHomeToggle)
        if model.showsSpentInHome {
          Text(verbatim: String(localized: "≈ \(MoneyText.formatted(spend.spent.totalMinor, home, locale: locale))", table: "Money"))
            .shadowFont(.headline).monospacedDigit().foregroundStyle(ShadowColor.textPrimary)
            .accessibilityIdentifier(MoneyAccessibilityID.overviewSpentHomeTotal)
          if let note = MoneyNotes.pending(spend.spent.pending) {
            Text(verbatim: note).shadowFont(.caption).foregroundStyle(ShadowColor.warningText).fixedSize(horizontal: false, vertical: true)
              .accessibilityIdentifier(MoneyAccessibilityID.overviewPendingNote)
          }
        }
      }
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    .shadowCard()
    .accessibilityElement(children: .contain)
    .accessibilityIdentifier(MoneyAccessibilityID.overviewSpent)
  }
}

/// The period's budgets: each one's standing while the period's month holds today, a past month's as it closed or was logged, and none for a past year.
private struct BudgetsRail: View {
  @Bindable var model: MoneyModel
  let budgets: PeriodBudgets
  @Environment(\.locale) private var locale

  var body: some View {
    MoneyCard(Text("Budgets", tableName: "Money")) {
      NavigationLink(value: MemoirRoute.money(.budgets)) { Text("Manage", tableName: "Money") }
        .accessibilityIdentifier(MoneyAccessibilityID.overviewBudgetsManage)
    } content: {
      switch budgets {
      case .current(let standings):
        current(standings)
        if TripPlanning.offers(standings) {
          NavigationLink(value: MemoirRoute.money(.planTrip)) {
            Label(title: { Text("Plan a Trip", tableName: "Money") }, icon: { Image(systemName: "airplane") })
          }
          .accessibilityIdentifier(MoneyAccessibilityID.overviewPlanTrip)
        }
      case .month(let month):
        ForEach(month.monthly) { standing in link(standing.id, BudgetRowContent(standing, locale: locale)) }
        ForEach(month.trips) { standing in link(standing.id, BudgetRowContent(standing, locale: locale)) }
      case .pastYear:
        MoneyProse(Text("Budgets are kept by month. Choose Month to see how each one went.", tableName: "Money"))
          .accessibilityIdentifier(MoneyAccessibilityID.overviewBudgetsByMonth)
      }
    }
  }

  @ViewBuilder
  private func current(_ standings: BudgetStandings) -> some View {
    if standings.unreadableBudgets > 0 {
      Text("Some budgets can’t be read until Memoir is updated.", tableName: "Money").shadowFont(.caption).foregroundStyle(ShadowColor.warningText)
        .accessibilityIdentifier(MoneyAccessibilityID.overviewBudgetsUnreadable)
    }
    if standings.offersConsolidated {
      Toggle(isOn: $model.showsConsolidated) { Text("Add up in \(standings.home.code)", tableName: "Money") }
        .accessibilityIdentifier(MoneyAccessibilityID.overviewConsolidatedToggle)
    }
    if model.showsConsolidated && standings.offersConsolidated {
      ConsolidatedView(
        content: ConsolidatedContent(standings.consolidated, locale: locale),
        identifier: standings.consolidated.isApproximate ? MoneyAccessibilityID.overviewConsolidatedApproximate : MoneyAccessibilityID.overviewConsolidated)
    } else {
      ForEach(standings.shownOnRail) { standing in link(standing.id, BudgetRowContent(standing, locale: locale)) }
    }
  }

  private func link(_ id: UUID, _ content: BudgetRowContent) -> some View {
    NavigationLink(value: MemoirRoute.money(.budget(id))) {
      BudgetRowView(content: content).contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .accessibilityIdentifier(MoneyAccessibilityID.overviewBudget(id))
  }
}

private struct PresetsCard: View {
  let entries: [ExpensePresetEntry]
  let logger: ExpensePresetLogger
  let outcome: (ExpensePresetTapOutcome) -> Void

  var body: some View {
    MoneyCard(Text("Presets", tableName: "Money"), identifier: MoneyAccessibilityID.overviewPresetsHeading) {
      NavigationLink(value: MemoirRoute.money(.presets)) { Text("Edit", tableName: "Money") }
        .accessibilityIdentifier(MoneyAccessibilityID.overviewPresetsEdit)
    } content: {
      if entries.isEmpty {
        MoneyProse(Text("No presets yet. Save an expense you log often as a preset to log it in one tap.", tableName: "Money"))
          .accessibilityIdentifier(MoneyAccessibilityID.overviewPresetsEmpty)
      } else {
        ExpensePresetChips(entries: entries, chipID: MoneyAccessibilityID.presetChip, mode: .logs(logger, ids: .money, outcome: outcome))
      }
    }
  }
}

/// The period's expenses, the first page of them, with the way to all of them.
private struct ExpensesCard: View {
  @Bindable var list: ExpenseListModel
  @Environment(\.locale) private var locale

  var body: some View {
    MoneyCard(Text("Expenses", tableName: "Money"), identifier: MoneyAccessibilityID.overviewExpensesHeading) {
      NavigationLink(value: MemoirRoute.money(.expenses(list.scope))) { Text("See All", tableName: "Money") }
        .accessibilityIdentifier(MoneyAccessibilityID.overviewExpensesSeeAll)
    } content: {
      MoneyLoadState(list.listing.state) { listing in
        ExpenseRows(listing: listing, list: list, locale: locale)
      }
      .frame(minHeight: Spacing.space10)
    }
  }
}

/// The period's categories in one currency, exactly as spent, with a picker of the period's currencies when it spent in more than one.
private struct BreakdownCard: View {
  @Bindable var model: MoneyModel
  let spend: RangeSpend
  @Environment(\.locale) private var locale

  var body: some View {
    MoneyCard(Text("Where it went", tableName: "Money")) {
      NavigationLink(value: MemoirRoute.money(.categories)) { Text("Manage Categories", tableName: "Money") }
        .accessibilityIdentifier(MoneyAccessibilityID.overviewCategoriesManage)
    } content: {
      let shown = model.breakdown(of: spend)
      if spend.breakdowns.count > 1, let shown {
        Picker(selection: Binding(get: { shown.currency }, set: { model.breakdownCurrency = $0 })) {
          ForEach(spend.breakdowns, id: \.currency) { breakdown in Text(verbatim: breakdown.currency.code).tag(breakdown.currency) }
        } label: {
          Text("Currency", tableName: "Money")
        }
        .pickerStyle(.segmented)
        .labelsHidden()
        .accessibilityIdentifier(MoneyAccessibilityID.overviewBreakdownCurrency)
      }
      if let shown {
        ForEach(shown.categories, id: \.category) { slice in row(slice, currency: shown.currency) }
      } else {
        MoneyProse(Text("Nothing logged in this range yet.", tableName: "Money"))
      }
    }
  }

  private func row(_ slice: CategorySlice, currency: CurrencyCode) -> some View {
    NavigationLink(value: MemoirRoute.money(.expenses(ExpenseListScope(filter: ExpenseFilter(dates: .span(spend.period), categories: [slice.category]))))) {
      VStack(alignment: .leading, spacing: Spacing.space1) {
        HStack(alignment: .firstTextBaseline) {
          Text(verbatim: "\(MoneyLabels.categoryName(slice.category)) · \(slice.count.formatted())").shadowFont(.subheadline)
          Spacer()
          Text(verbatim: MoneyText.formatted(slice.totalMinor, currency, locale: locale)).shadowFont(.subheadline).monospacedDigit()
        }
        ProgressView(value: Double(slice.totalMinor > 0 ? max(slice.percentOfLargest, 2) : 0), total: 100).progressViewStyle(.shadowLinear)
          .accessibilityHidden(true)
      }
      .foregroundStyle(ShadowColor.textPrimary)
      .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .accessibilityIdentifier(MoneyAccessibilityID.overviewCategory(slice.category.key))
  }
}

private struct SubscriptionsRail: View {
  let overview: MoneyOverview
  @Environment(\.locale) private var locale

  var body: some View {
    MoneyCard(Text("Subscriptions", tableName: "Money")) {
      NavigationLink(value: MemoirRoute.money(.subscriptions)) { Text("All \(overview.subscriptions.activeCount)", tableName: "Money") }
        .accessibilityIdentifier(MoneyAccessibilityID.overviewSubscriptionsAll)
    } content: {
      let monthly = MoneyText.formatted(overview.subscriptions.monthlyMinor, overview.home, locale: locale)
      MoneyProse(
        Text(
          "\(monthly) a month across everything active. Nothing is ever charged for you — each cycle waits for your confirmation.", tableName: "Money"))
    }
  }
}

/// The Money screens' sentences that count things, with their plurals in `Money.xcstrings`.
enum MoneyNotes {
  /// Decision 7: what the totals leave out instead of adding it as nothing.
  static func pending(_ pending: PendingConversions) -> String? {
    var parts = [String]()
    if pending.awaitingRate > 0 {
      parts.append(String(localized: "\(pending.awaitingRate) expenses wait for an exchange rate and are left out of these totals.", table: "Money"))
    }
    if pending.unconvertible > 0 {
      parts.append(String(localized: "\(pending.unconvertible) expenses can’t be converted and are left out of these totals.", table: "Money"))
    }
    return parts.isEmpty ? nil : parts.joined(separator: " ")
  }

  static func daysLogged(_ days: Int) -> String {
    String(localized: "\(days) days logged", table: "Money")
  }

  static func daysLeft(_ days: Int) -> String {
    String(localized: "\(days) days left in the month", table: "Money")
  }

  /// Short counts of what a sum left out, for a caption.
  static func leftOut(_ pending: PendingConversions) -> [String] {
    leftOut(awaitingRate: pending.awaitingRate, unconvertible: pending.unconvertible)
  }

  static func leftOut(awaitingRate: Int, unconvertible: Int) -> [String] {
    var parts = [String]()
    if awaitingRate > 0 { parts.append(String(localized: "\(awaitingRate) rate pending", table: "Money")) }
    if unconvertible > 0 { parts.append(String(localized: "\(unconvertible) can’t be converted", table: "Money")) }
    return parts
  }

  static func unconvertedSubscriptions(_ pending: PendingConversions) -> String? {
    guard pending.count > 0 else { return nil }
    let currencies = pending.currencies.map(\.code).joined(separator: "/")
    guard !currencies.isEmpty else { return String(localized: "\(pending.count) not converted", table: "Money") }
    return String(localized: "\(pending.count) not converted — no \(currencies) rate yet", table: "Money")
  }

  static func subscriptions(_ overview: MoneyOverview, name: (UUID) -> String?, locale: Locale) -> String {
    let active = String(localized: "\(overview.subscriptions.activeCount) active", table: "Money")
    if let unconverted = unconvertedSubscriptions(overview.subscriptions.pending) { return [active, unconverted].joined(separator: " · ") }
    switch overview.highlight {
    case nil:
      return active
    case .next(let id, let due):
      let day = MoneyDates.text(due, locale: locale, showsYear: false)
      guard let name = name(id) else { return [active, String(localized: "next on \(day)", table: "Money")].joined(separator: " · ") }
      return [active, String(localized: "next \(name) on \(day)", table: "Money")].joined(separator: " · ")
    case .overdue(_, _, let count) where count > 1:
      return [active, String(localized: "\(count) charges waiting to be confirmed", table: "Money")].joined(separator: " · ")
    case .overdue(let id, let due, _):
      let day = MoneyDates.text(due, locale: locale, showsYear: false)
      let subject = name(id) ?? String(localized: "A subscription", table: "Money")
      return [active, String(localized: "\(subject) was due \(day)", table: "Money")].joined(separator: " · ")
    }
  }
}
