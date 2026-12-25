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
  @Environment(AccrueNavigator.self) private var navigator: AccrueNavigator?

  init(context: AccrueScreenContext) {
    _model = State(initialValue: OverviewModel(context: context))
    _savings = State(initialValue: SavingsModel(context: context))
    _presets = State(initialValue: ExpensePresetsModel(context: context))
    _logger = State(initialValue: ExpensePresetLogger(context: context))
  }

  var body: some View {
    MoneyLoadState(model.overview.state) { overview in
      MoneyLoadState(model.period.state) { period in
        if period.spend.currencies.isEmpty {
          NoBudgetsYet(identifier: MoneyAccessibilityID.overviewNoBudget, actionIdentifier: MoneyAccessibilityID.overviewAddBudget)
        } else {
          OverviewContent(model: model, savings: savings.value, presets: shownPresets, overview: overview, period: period)
        }
      }
    }
    .navigationTitle(Text(AccrueDestination.overview.title))
    .toolbar {
      if navigator?.layout != .tabs {
        ToolbarItem {
          NavigationLink(value: AccrueRoute.money(.newExpense)) {
            Label(title: { Text("Add Expense", tableName: "Money") }, icon: { Image(systemName: "plus") })
          }
          .shadowBarItem()
          .accessibilityIdentifier(MoneyAccessibilityID.overviewAddExpense)
        }
      }
    }
    .shadowScreen(.root)
    .expensePresetQuantitySheet($asking, logger: logger) { navigator?.push(.money(.newExpenseFrom($0))) }
    .sectionTask { [model] in await model.run() }
    .sectionTask { [model] in await model.subscriptions.run() }
    .sectionTask { [savings] in await savings.run() }
    .sectionTask { [presets] in await presets.run() }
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
}

private struct OverviewPresets {
  let entries: [ExpensePresetEntry]
  let logger: ExpensePresetLogger
  let outcome: (ExpensePresetTapOutcome) -> Void
}

/// The budgets first, all of them, then what waits for the owner, then the period in more detail.
private struct OverviewContent: View {
  let model: OverviewModel
  let savings: SavingsSnapshot?
  let presets: OverviewPresets?
  let overview: MoneyOverview
  let period: MoneyPeriod
  @Environment(ReminderScheduler.self) private var reminders: ReminderScheduler?

  var body: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: Spacing.space4) {
        if overview.unreadable > 0 {
          ShadowCallout(
            Text("Some money records can’t be read", tableName: "Money"),
            message: Text("They were written by a newer version of Shadow Accrue. Update the app to see them.", tableName: "Money"), intent: .warning,
            identifier: MoneyAccessibilityID.overviewUnreadableNote
          )
        }
        PeriodBar(model: model, period: period)
        ShadowAdaptiveColumns(minColumnWidth: MoneyLayout.columnMinWidth) {
          BudgetsCard(budgets: period.budgets)
          DueChargesCard(model: model.subscriptions)
          if let reminders, reminders.awaitsPermission { ReminderPermissionCard(scheduler: reminders) }
          if let presets { PresetsCard(presets: presets) }
          ExpensesCard(list: model.list)
          SpendingCard(period: period.spend)
          UpcomingCard(model: model.subscriptions, totals: overview.subscriptions)
          if let pots = savings.map({ SavingsGlanceCard.shown($0.overview.pots) }), !pots.isEmpty { SavingsGlanceCard(pots: pots) }
        }
      }
      .padding(Spacing.space4)
    }
  }
}

/// The range, and the period of it the figures below are for, stepped back to the earliest expense and forward to today.
private struct PeriodBar: View {
  @Bindable var model: OverviewModel
  let period: MoneyPeriod
  @Environment(\.locale) private var locale

  var body: some View {
    ViewThatFits(in: .horizontal) {
      HStack(spacing: Spacing.space2) {
        stepper
        Spacer(minLength: Spacing.space2)
        picker.fixedSize()
      }
      VStack(alignment: .leading, spacing: Spacing.space2) {
        stepper
        picker
      }
    }
  }

  private var picker: some View {
    Picker(selection: Binding(get: { model.range }, set: { model.select($0) })) {
      ForEach(FinanceRange.allCases, id: \.self) { range in Text(verbatim: MoneyLabels.rangeTitle(range)).tag(range) }
    } label: {
      Text("Range", tableName: "Money")
    }
    .pickerStyle(.menu)
    .labelsHidden()
    .accessibilityIdentifier(MoneyAccessibilityID.overviewRange)
  }

  private var stepper: some View {
    HStack(spacing: Spacing.space1) {
      Button {
        model.stepBack()
      } label: {
        step(Text("Previous Period", tableName: "Money"), systemImage: "chevron.left")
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
        step(Text("Next Period", tableName: "Money"), systemImage: "chevron.right")
      }
      .disabled(!model.canStepForward)
      .accessibilityIdentifier(MoneyAccessibilityID.overviewPeriodNext)
    }
    .buttonStyle(.borderless)
  }

  private func step(_ title: Text, systemImage: String) -> some View {
    Label(title: { title }, icon: { Image(systemName: systemImage) }).labelStyle(.iconOnly)
      .frame(minWidth: ShadowMetrics.tapTarget, minHeight: ShadowMetrics.tapTarget)
      .contentShape(Rectangle())
  }
}

/// The period's budgets: each one's standing while the period's month holds today, a past month's as it closed or was logged, and none for a past year.
private struct BudgetsCard: View {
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
    ForEach(standings.shownOnOverview) { standing in link(standing.id, BudgetRowContent(standing, locale: locale)) }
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

/// What the period spent and where it went, each currency on its own.
private struct SpendingCard: View {
  let period: RangeSpend

  var body: some View {
    MoneyCard(Text(verbatim: MoneyLabels.spentTitle(period))) {
      ForEach(period.currencies) { spend in
        CurrencySpending(period: period, spend: spend)
        if spend.id != period.currencies.last?.id { Divider() }
      }
    }
  }
}

private struct CurrencySpending: View {
  private static let shownFirst = 4

  let period: RangeSpend
  let spend: CurrencySpend
  @State private var showsAll = false
  @Environment(\.locale) private var locale

  var body: some View {
    let code = spend.currency.code
    VStack(alignment: .leading, spacing: Spacing.space3) {
      VStack(alignment: .leading, spacing: Spacing.space05) {
        Text(verbatim: MoneyText.formatted(spend.totalMinor, spend.currency, locale: locale))
          .shadowFont(.title3).monospacedDigit().foregroundStyle(ShadowColor.textPrimary)
          .accessibilityIdentifier(MoneyAccessibilityID.overviewSpentTotal(code))
        if spend.delta != nil {
          Text(verbatim: MoneyLabels.comparison(spend.delta, in: period)).shadowFont(.caption).foregroundStyle(ShadowColor.textSecondary)
            .accessibilityIdentifier(MoneyAccessibilityID.overviewSpentComparison(code))
        }
      }
      ForEach(showsAll ? spend.categories : Array(spend.categories.prefix(Self.shownFirst)), id: \.category) { slice in row(slice) }
      if !showsAll, spend.categories.count > Self.shownFirst {
        Button {
          showsAll = true
        } label: {
          Text("Show \(spend.categories.count - Self.shownFirst) More", tableName: "Money")
        }
        .cardLinks()
        .accessibilityIdentifier(MoneyAccessibilityID.overviewSpentShowAll(code))
      }
    }
  }

  private func row(_ slice: CategorySlice) -> some View {
    let currencies: Set<CurrencyCode> = period.currencies.count > 1 ? [spend.currency] : []
    let filter = ExpenseFilter(dates: .span(period.period), currencies: currencies, categories: [slice.category])
    return NavigationLink(value: AccrueRoute.money(.expenses(ExpenseListScope(filter: filter)))) {
      ShadowListRow(title: Text(verbatim: MoneyLabels.categoryName(slice.category, label: slice.label)), accessory: .chevron) {
        ShadowSymbolTile(systemImage: MoneyLabels.categorySymbol(slice.category))
      } trailing: {
        Text(verbatim: MoneyText.formatted(slice.totalMinor, spend.currency, locale: locale)).shadowFont(.body).monospacedDigit().foregroundStyle(ShadowColor.textPrimary)
      }
    }
    .buttonStyle(.plain)
    .accessibilityIdentifier(MoneyAccessibilityID.overviewCategory("\(spend.currency.code)-\(slice.category.key)"))
  }
}

/// Subscription cycles that came due and wait for the owner, confirmed in place; nothing when none does.
private struct DueChargesCard: View {
  let model: SubscriptionsModel
  @Environment(\.locale) private var locale

  var body: some View {
    let due = model.overview.state.value?.awaitingConfirmation ?? []
    if !due.isEmpty || model.failure != nil || model.notice != nil {
      MoneyCard(Text("Waiting for you", tableName: "Money"), identifier: MoneyAccessibilityID.overviewDueHeading) {
        if let failure = model.failure {
          MoneyFailureMessage(failure: failure, identifier: MoneyAccessibilityID.overviewDueFailure)
        } else if let notice = model.notice {
          ShadowButtonRow(spacing: Spacing.space3) {
            Text(verbatim: notice).shadowFont(.footnote).foregroundStyle(ShadowColor.successText).accessibilityIdentifier(MoneyAccessibilityID.overviewDueNotice)
            if model.canTakeBack { TakeBackButton(model: model, identifier: MoneyAccessibilityID.overviewDueUndo) }
          }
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
    ConfirmChargeButton(standing: standing, model: model, identifier: MoneyAccessibilityID.overviewDueConfirm(standing.subscription.id))
  }
}

/// What the subscriptions cost a month and the next few renewals; nothing until there is a subscription.
private struct UpcomingCard: View {
  private static let shown = 3

  let model: SubscriptionsModel
  let totals: [SubscriptionTotals]
  @Environment(\.locale) private var locale

  var body: some View {
    if let overview = model.overview.state.value, !overview.items.isEmpty {
      MoneyCard(Text("Coming up", tableName: "Money")) {
        NavigationLink(value: AccrueRoute.destination(.subscriptions)) { Text("See All", tableName: "Money") }
          .accessibilityLabel(Text("All Subscriptions", tableName: "Money"))
          .accessibilityIdentifier(MoneyAccessibilityID.overviewSubscriptionsAll)
      } content: {
        Text(verbatim: monthly).shadowFont(.subheadline).monospacedDigit().foregroundStyle(ShadowColor.textSecondary)
          .accessibilityIdentifier(MoneyAccessibilityID.overviewSubscriptionsMonthly)
        ForEach(overview.upcoming.prefix(Self.shown), id: \.self) { charge in UpcomingChargeRow(charge: charge, name: model.name(of: charge.subscription)) }
      }
    }
  }

  private var monthly: String {
    let active = totals.filter { $0.activeCount > 0 }
    guard !active.isEmpty else { return String(localized: "Every subscription is paused.", table: "Money") }
    let amounts = active.map { MoneyText.formatted($0.monthlyMinor, $0.currency, locale: locale) }.joined(separator: " · ")
    return String(localized: "Subscriptions: \(amounts) a month", table: "Money")
  }
}

extension SubscriptionsOverview {
  var awaitingConfirmation: [SubscriptionStanding] {
    items.filter { $0.subscription.active && ($0.dueState == .due || $0.dueState == .overdue) }
  }
}
