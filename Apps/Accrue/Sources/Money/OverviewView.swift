import AccrueCore
import Foundation
import ShadowAppShell
import ShadowDesignSystem
import SwiftUI

struct OverviewView: View {
  @State private var model: OverviewModel
  @State private var savings: SavingsModel
  @State private var presets: ExpensePresetsModel
  @State private var logger: ExpensePresetLogger
  @State private var asking: ExpensePresetEntry?
  @Environment(\.locale) private var locale
  @Environment(\.dynamicTypeSize) private var dynamicTypeSize
  @Environment(AccrueNavigator.self) private var navigator: AccrueNavigator?

  init(context: AccrueScreenContext) {
    _model = State(initialValue: OverviewModel(context: context))
    _savings = State(initialValue: SavingsModel(context: context))
    _presets = State(initialValue: ExpensePresetsModel(context: context))
    _logger = State(initialValue: ExpensePresetLogger(context: context))
  }

  var body: some View {
    MoneyLoadState(model.overview.state) { overview in
      if let overview {
        MoneyLoadState(model.period.state) { period in
          if let period {
            OverviewContent(model: model, savings: savings.value, presets: shownPresets, overview: overview, period: period)
          } else {
            OverviewNoCurrency()
          }
        }
      } else {
        OverviewNoCurrency()
      }
    }
    .navigationTitle(Text(AccrueDestination.overview.title))
    .navigationSubtitle(subtitle)
    .toolbar {
      if navigator?.layout != .tabs {
        ToolbarItem {
          NavigationLink(value: AccrueRoute.money(.newExpense)) {
            Label(title: { Text("Add Expense", tableName: "Money") }, icon: { Image(systemName: "plus") })
          }
          .disabled(model.overview.state.value == .some(nil))
          .shadowBarItem()
          .accessibilityIdentifier(MoneyAccessibilityID.overviewAddExpense)
        }
      }
    }
    .shadowScreen(.root)
    .expensePresetQuantitySheet($asking, logger: logger) { navigator?.push(.money(.newExpenseFrom($0))) }
    .task { await model.run() }
    .task { await model.subscriptions.run() }
    .task { await savings.run() }
    .task { await presets.run() }
  }

  /// The tab bar's quick add already offers the presets.
  private var shownPresets: OverviewPresets? {
    guard navigator?.layout != .tabs, let entries = presets.presets.state.value else { return nil }
    return OverviewPresets(entries: entries, logger: logger, outcome: handle)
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
private struct OverviewNoCurrency: View {
  var body: some View {
    ShadowContentUnavailable(
      Text("No home currency yet", tableName: "Money"), systemImage: "banknote",
      message: Text("Money totals are kept in your home currency. Choose it in Settings, under Money.", tableName: "Money"),
      identifier: MoneyAccessibilityID.overviewNoCurrency
    ) {
      NavigationLink(value: AccrueRoute.destination(.settings)) { Text("Open Settings", tableName: "Money") }
        .buttonStyle(.borderedProminent)
        .accessibilityIdentifier(MoneyAccessibilityID.overviewOpenSettings)
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity)
  }
}

private struct OverviewPresets {
  let entries: [ExpensePresetEntry]
  let logger: ExpensePresetLogger
  let outcome: (ExpensePresetTapOutcome) -> Void
}

private struct OverviewContent: View {
  let model: OverviewModel
  let savings: SavingsSnapshot?
  let presets: OverviewPresets?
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
            message: Text("They were written by a newer version of Shadow Accrue. Update the app to see them.", tableName: "Money"), intent: .warning,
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
            caption: Text(verbatim: MoneyNotes.subscriptions(overview, name: model.subscriptions.name(of:), locale: locale))
          )
          .accessibilityIdentifier(MoneyAccessibilityID.overviewSubscriptionsMonthly)
          ShadowStatistic(
            Text("Average day", tableName: "Money"), value: money(spend.averagePerDayMinor),
            caption: Text(verbatim: ([MoneyNotes.daysLogged(spend.daysLogged)] + MoneyNotes.leftOut(spend.spent.pending)).joined(separator: " · "))
          )
          .accessibilityIdentifier(MoneyAccessibilityID.overviewAverageDay)
        }
        ShadowAdaptiveColumns(minColumnWidth: MoneyLayout.columnMinWidth) {
          DueChargesCard(model: model.subscriptions)
          if let presets { PresetsCard(presets: presets) }
          BudgetsRail(model: model, budgets: period.budgets)
          ExpensesCard(list: model.list)
          BreakdownCard(model: model, spend: spend)
          if let savings { SavingsGlanceCard(snapshot: savings) }
          UpcomingCard(model: model.subscriptions, overview: overview)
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
  @Bindable var model: OverviewModel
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
  @Bindable var model: OverviewModel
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
        Toggle(isOn: $model.showsSpentInHome) { Text("In \(home.code)", tableName: "Money") }
          .shadowFont(.footnote)
          .accessibilityLabel(Text("Show total in \(home.code)", tableName: "Money"))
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
  @Bindable var model: OverviewModel
  let budgets: PeriodBudgets
  @Environment(\.locale) private var locale

  var body: some View {
    MoneyCard(Text("Budgets", tableName: "Money")) {
      NavigationLink(value: AccrueRoute.destination(.budgets)) { Text("Manage", tableName: "Money") }
        .accessibilityIdentifier(MoneyAccessibilityID.overviewBudgetsManage)
    } content: {
      switch budgets {
      case .current(let standings):
        current(standings)
        if TripPlanning.offers(standings) {
          NavigationLink(value: AccrueRoute.money(.planTrip)) {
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
      Text("Some budgets can’t be read until Shadow Accrue is updated.", tableName: "Money").shadowFont(.caption).foregroundStyle(ShadowColor.warningText)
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
    NavigationLink(value: AccrueRoute.money(.budget(id))) {
      BudgetRowView(content: content).contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .accessibilityIdentifier(MoneyAccessibilityID.overviewBudget(id))
  }
}

private struct PresetsCard: View {
  let presets: OverviewPresets

  var body: some View {
    MoneyCard(Text("Presets", tableName: "Money"), identifier: MoneyAccessibilityID.overviewPresetsHeading) {
      NavigationLink(value: AccrueRoute.destination(.presets)) { Text("Edit", tableName: "Money") }
        .accessibilityIdentifier(MoneyAccessibilityID.overviewPresetsEdit)
    } content: {
      if presets.entries.isEmpty {
        MoneyProse(Text("No presets yet. Save an expense you log often as a preset to log it in one tap.", tableName: "Money"))
          .accessibilityIdentifier(MoneyAccessibilityID.overviewPresetsEmpty)
      } else {
        ExpensePresetChips(entries: presets.entries, chipID: MoneyAccessibilityID.presetChip, mode: .logs(presets.logger, ids: .money, outcome: presets.outcome))
      }
    }
  }
}

/// The period's first few expenses, with the way to all of them.
private struct ExpensesCard: View {
  @Bindable var list: ExpenseListModel
  @Environment(\.locale) private var locale

  var body: some View {
    MoneyCard(Text("Expenses", tableName: "Money"), identifier: MoneyAccessibilityID.overviewExpensesHeading) {
      NavigationLink(value: AccrueRoute.money(.expenses(list.scope))) { Text("See All", tableName: "Money") }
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
  @Bindable var model: OverviewModel
  let spend: RangeSpend
  @Environment(\.locale) private var locale

  var body: some View {
    MoneyCard(Text("Where it went", tableName: "Money")) {
      NavigationLink(value: AccrueRoute.destination(.categories)) { Text("Manage Categories", tableName: "Money") }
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
    NavigationLink(value: AccrueRoute.money(.expenses(ExpenseListScope(filter: ExpenseFilter(dates: .span(spend.period), categories: [slice.category]))))) {
      VStack(alignment: .leading, spacing: Spacing.space1) {
        HStack(alignment: .firstTextBaseline) {
          Text(verbatim: "\(MoneyLabels.categoryName(slice.category)) · \(slice.count.formatted())").shadowFont(.subheadline)
          Spacer()
          Text(verbatim: MoneyText.formatted(slice.totalMinor, currency, locale: locale)).shadowFont(.subheadline).monospacedDigit()
        }
        ProgressView(value: Double(slice.totalMinor > 0 ? max(slice.percentOfLargest, 2) : 0), total: 100).progressViewStyle(.shadowMeter)
          .accessibilityHidden(true)
      }
      .foregroundStyle(ShadowColor.textPrimary)
      .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .accessibilityIdentifier(MoneyAccessibilityID.overviewCategory(slice.category.key))
  }
}

/// Subscription cycles that came due and wait for the owner, confirmed in place; nothing when none does.
private struct DueChargesCard: View {
  let model: SubscriptionsModel
  @Environment(\.locale) private var locale

  var body: some View {
    let due = (model.overview.state.value ?? nil)?.awaitingConfirmation ?? []
    if !due.isEmpty || model.failure != nil || model.notice != nil {
      MoneyCard(Text("Waiting for you", tableName: "Money"), identifier: MoneyAccessibilityID.overviewDueHeading) {
        if let failure = model.failure {
          MoneyFailureMessage(failure: failure, identifier: MoneyAccessibilityID.overviewDueFailure)
        } else if let notice = model.notice {
          Text(verbatim: notice).shadowFont(.footnote).foregroundStyle(ShadowColor.successText).accessibilityIdentifier(MoneyAccessibilityID.overviewDueNotice)
        }
        ForEach(due, id: \.subscription.id) { standing in row(standing) }
      }
    }
  }

  private func row(_ standing: SubscriptionStanding) -> some View {
    let subscription = standing.subscription
    let day = MoneyDates.text(standing.nextDue, locale: locale)
    return ViewThatFits(in: .horizontal) {
      HStack(spacing: Spacing.space3) {
        label(subscription, day: day)
        Spacer(minLength: Spacing.space2)
        confirm(standing)
      }
      VStack(alignment: .leading, spacing: Spacing.space2) {
        label(subscription, day: day)
        confirm(standing)
      }
    }
    .disabled(model.working.contains(subscription.id))
  }

  private func label(_ subscription: SubscriptionRecord, day: String) -> some View {
    VStack(alignment: .leading, spacing: Spacing.space05) {
      Text(verbatim: subscription.name).shadowFont(.subheadline).fontWeight(.semibold).foregroundStyle(ShadowColor.textPrimary)
      Text("\(MoneyText.formatted(subscription.amountMinor, subscription.currency, locale: locale)) · due \(day)", tableName: "Money")
        .shadowFont(.caption).monospacedDigit().foregroundStyle(ShadowColor.textSecondary)
    }
    .accessibilityElement(children: .combine)
  }

  private func confirm(_ standing: SubscriptionStanding) -> some View {
    Button {
      Task { await model.confirm(standing, locale: locale) }
    } label: {
      Text("Confirm Charge", tableName: "Money")
    }
    .buttonStyle(.shadowBordered)
    .accessibilityLabel(Text("Confirm the \(standing.subscription.name) charge", tableName: "Money"))
    .accessibilityIdentifier(MoneyAccessibilityID.overviewDueConfirm(standing.subscription.id))
  }
}

/// The next few renewals, with the way to every subscription.
private struct UpcomingCard: View {
  private static let shown = 3

  let model: SubscriptionsModel
  let overview: MoneyOverview
  @Environment(\.locale) private var locale

  var body: some View {
    MoneyCard(Text("Coming up", tableName: "Money")) {
      NavigationLink(value: AccrueRoute.destination(.subscriptions)) { Text("All \(overview.subscriptions.activeCount)", tableName: "Money") }
        .accessibilityLabel(Text("All Subscriptions", tableName: "Money"))
        .accessibilityIdentifier(MoneyAccessibilityID.overviewSubscriptionsAll)
    } content: {
      let upcoming = (model.overview.state.value ?? nil)?.upcoming ?? []
      if upcoming.isEmpty {
        MoneyProse(Text("Nothing renews in the next month.", tableName: "Money"))
      }
      ForEach(upcoming.prefix(Self.shown), id: \.self) { charge in UpcomingChargeRow(charge: charge, name: model.name(of: charge.subscription)) }
    }
  }
}

extension SubscriptionsOverview {
  var awaitingConfirmation: [SubscriptionStanding] {
    items.filter { $0.subscription.active && ($0.dueState == .due || $0.dueState == .overdue) }
  }
}
