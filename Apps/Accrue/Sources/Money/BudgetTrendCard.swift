import AccrueCore
import Charts
import Foundation
import ShadowDesignSystem
import SwiftUI

/// One bar of the trend: a month's spending against its limit, in the budget's currency.
struct BudgetTrendBar: Equatable, Identifiable {
  let month: LocalDate
  let label: String
  let spent: Double
  let limit: Double?
  let accessibilityLabel: String
  let accessibilityValue: String

  var id: LocalDate { month }
}

/// The trend's words and plotted values, built from `BudgetTrend` alone.
struct BudgetTrendContent: Equatable {
  let title: String
  let caption: String
  let bars: [BudgetTrendBar]
  let trips: [BudgetTripRow]

  init(_ trend: BudgetTrend, locale: Locale) {
    let currency = trend.budget.currency
    let money = { (minor: Int64) in MoneyText.formatted(minor, currency, locale: locale) }
    let plotted = { (minor: Int64) in NSDecimalNumber(decimal: MoneyText.decimal(minor, exponent: MoneyText.exponent(of: currency) ?? 0)).doubleValue }
    title = BudgetCopy.name(of: trend.budget)
    caption = String(localized: "In \(currency.code), without what was paid from savings. The line is each month’s limit.", table: "Money")
    bars = trend.months.map { month in
      let name = MoneyDates.month(month.period.start, locale: locale)
      var value =
        month.limitMinor.map { String(localized: "\(money(month.spentMinor)) of \(money($0))", table: "Money") }
        ?? String(localized: "\(money(month.spentMinor)) spent", table: "Money")
      if let limit = month.limit, let reduction = BudgetCopy.reduction(limit, currency: currency, locale: locale) { value += ", \(reduction)" }
      return BudgetTrendBar(
        month: month.period.start, label: MoneyDates.shortMonth(month.period.start, locale: locale), spent: plotted(month.spentMinor), limit: month.limitMinor.map(plotted),
        accessibilityLabel: name, accessibilityValue: value)
    }
    trips = trend.trips.map { BudgetTripRow($0, locale: locale) }
  }
}

/// A trip of the trend's months: its name, dates and spending against its limit in its own currency.
struct BudgetTripRow: Equatable, Identifiable {
  let id: UUID
  let name: String
  let dates: String
  let amount: String

  init(_ standing: BudgetPeriodStanding, locale: Locale) {
    let currency = standing.budget.currency
    let money = { (minor: Int64) in MoneyText.formatted(minor, currency, locale: locale) }
    id = standing.id
    name = BudgetCopy.name(of: standing.budget)
    dates = BudgetCopy.dates(standing.period.start, standing.period.end, locale: locale)
    amount =
      standing.limitMinor.map { String(localized: "\(money(standing.spend.spentMinor)) of \(money($0))", table: "Money") }
      ?? String(localized: "\(money(standing.spend.spentMinor)) spent", table: "Money")
  }
}

/// A monthly budget's last twelve months as bars against its limit, picked from a menu, with the trips of those months; a bar opens its
/// month's expenses.
struct BudgetTrendCard: View {
  @Bindable var model: BudgetsModel
  let trend: BudgetTrend
  @Environment(\.locale) private var locale
  @Environment(AccrueNavigator.self) private var navigator: AccrueNavigator?

  var body: some View {
    let content = BudgetTrendContent(trend, locale: locale)
    MoneyCard(Text("Last 12 months", tableName: "Money"), identifier: MoneyAccessibilityID.budgetsTrendHeading) {
      if trend.monthlyBudgets.count > 1 {
        Picker(selection: Binding(get: { trend.budget.id }, set: { model.trendBudget = $0 })) {
          ForEach(trend.monthlyBudgets) { budget in Text(verbatim: BudgetCopy.name(of: budget)).tag(budget.id) }
        } label: {
          Text("Budget", tableName: "Money")
        }
        .pickerStyle(.menu)
        .labelsHidden()
        .fixedSize()
        .accessibilityIdentifier(MoneyAccessibilityID.budgetsTrendBudget)
      }
    } content: {
      Text(verbatim: content.caption).shadowFont(.footnote).foregroundStyle(ShadowColor.textSecondary).fixedSize(horizontal: false, vertical: true)
      BudgetTrendChart(content: content) { open(month: $0) }
      if !content.trips.isEmpty {
        Text("Trips", tableName: "Money").shadowFont(.subheadline).fontWeight(.semibold).foregroundStyle(ShadowColor.textPrimary).accessibilityAddTraits(.isHeader)
        ForEach(content.trips) { trip in
          NavigationLink(value: AccrueRoute.money(.budget(trip.id))) {
            VStack(alignment: .leading, spacing: Spacing.space05) {
              ViewThatFits(in: .horizontal) {
                HStack(alignment: .firstTextBaseline) {
                  name(of: trip).lineLimit(1)
                  Spacer(minLength: Spacing.space2)
                  amount(of: trip).lineLimit(1)
                }
                VStack(alignment: .leading, spacing: Spacing.space05) {
                  name(of: trip)
                  amount(of: trip)
                }
              }
              Text(verbatim: trip.dates).shadowFont(.caption).foregroundStyle(ShadowColor.textSecondary)
            }
            .contentShape(Rectangle())
          }
          .buttonStyle(.plain)
          .accessibilityElement(children: .combine)
          .accessibilityIdentifier(MoneyAccessibilityID.budgetsTrendTrip(trip.id))
        }
      }
    }
  }

  private func name(of trip: BudgetTripRow) -> some View {
    Text(verbatim: trip.name).shadowFont(.subheadline).foregroundStyle(ShadowColor.textPrimary)
  }

  private func amount(of trip: BudgetTripRow) -> some View {
    Text(verbatim: trip.amount).shadowFont(.subheadline).monospacedDigit().foregroundStyle(ShadowColor.textPrimary).minimumScaleFactor(0.7)
  }

  private func open(month day: LocalDate) {
    guard let month = DateSpan.month(of: day) else { return }
    let filter = ExpenseFilter(dates: .span(month), budgets: [trend.budget.id])
    navigator?.push(.money(.expenses(ExpenseListScope(filter: filter))))
  }
}

struct BudgetTrendChart: View {
  let content: BudgetTrendContent
  let select: (LocalDate) -> Void
  @Environment(\.dynamicTypeSize) private var dynamicTypeSize

  /// The months named under the bars, thinned until their names fit side by side on an iPhone at the text size.
  static func labels(of bars: [BudgetTrendBar], at size: DynamicTypeSize) -> [String] {
    let most = size.isAccessibilitySize ? 4 : size > .large ? 6 : 12
    let step = max(1, (bars.count + most - 1) / most)
    return bars.enumerated().filter { ($0.offset - bars.count + 1).isMultiple(of: step) }.map(\.element.label)
  }

  var body: some View {
    let spent = String(localized: "Spent", table: "Money")
    let limit = String(localized: "Limit", table: "Money")
    let month = String(localized: "Month", table: "Money")
    let named = Set(Self.labels(of: content.bars, at: dynamicTypeSize))
    Chart {
      ForEach(content.bars) { bar in
        BarMark(x: .value(month, bar.label), y: .value(spent, bar.spent))
          .foregroundStyle(ShadowChartPalette.single)
          .cornerRadius(Radius.sm / 2)
          .accessibilityLabel(Text(verbatim: bar.accessibilityLabel))
          .accessibilityValue(Text(verbatim: bar.accessibilityValue))
      }
      ForEach(content.bars.filter { $0.limit != nil }) { bar in
        LineMark(x: .value(month, bar.label), y: .value(limit, bar.limit ?? 0), series: .value(limit, limit))
          .foregroundStyle(ShadowColor.textSecondary)
          .lineStyle(StrokeStyle(lineWidth: 2, dash: [4, 3]))
          .interpolationMethod(.stepCenter)
          .accessibilityHidden(true)
      }
    }
    .chartXScale(domain: content.bars.map(\.label))
    .chartXAxis {
      // An axis of categories draws every one whatever `values` it is given.
      AxisMarks { value in
        if let label = value.as(String.self), named.contains(label) {
          AxisValueLabel().font(Font.shadow(.caption)).foregroundStyle(ShadowColor.textSecondary)
        }
      }
    }
    .shadowChartStyle()
    .chartOverlay { proxy in
      GeometryReader { geometry in
        Rectangle().fill(.clear).contentShape(Rectangle())
          .onTapGesture { location in
            guard let plot = proxy.plotFrame else { return }
            let x = location.x - geometry[plot].origin.x
            guard let label: String = proxy.value(atX: x), let bar = content.bars.first(where: { $0.label == label }) else { return }
            select(bar.month)
          }
          .accessibilityHidden(true)
      }
    }
    .frame(height: 180)
    .accessibilityIdentifier(MoneyAccessibilityID.budgetsTrendChart)
    .accessibilityActions {
      ForEach(content.bars) { bar in
        Button(String(localized: "Show \(bar.accessibilityLabel)", table: "Money")) { select(bar.month) }
      }
    }
    .shadowAccessibilityChart(
      ShadowChartAudioGraph(
        title: content.title, summary: content.bars.map { "\($0.accessibilityLabel): \($0.accessibilityValue)" }.joined(separator: "; "),
        categories: content.bars.map(\.label), xTitle: month, yTitle: spent,
        series: [.init(spent, values: content.bars.map(\.spent)), .init(limit, values: content.bars.map { $0.limit ?? .nan }, isContinuous: true)]))
  }
}
