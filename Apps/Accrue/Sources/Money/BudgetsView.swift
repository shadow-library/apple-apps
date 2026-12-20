import AccrueCore
import Foundation
import ShadowAppShell
import ShadowDesignSystem
import SwiftUI

/// Every budget with its current period: the monthly ones, one per currency, and the trips, before, during and after them.
struct BudgetsView: View {
  @State private var model: BudgetsModel
  @Environment(\.locale) private var locale

  init(context: AccrueScreenContext) {
    _model = State(initialValue: BudgetsModel(context: context))
  }

  var body: some View {
    MoneyLoadState(model.standings.state) { standings in
      if standings.budgets.isEmpty && standings.unreadableBudgets == 0 {
        NoBudgetsYet(identifier: MoneyAccessibilityID.budgetsEmpty, actionIdentifier: MoneyAccessibilityID.budgetsEmptyAdd)
      } else {
        content(standings)
      }
    }
    .navigationTitle(Text(AccrueDestination.budgets.title))
    .toolbar {
      ToolbarItem {
        NavigationLink(value: AccrueRoute.money(.newBudget)) {
          Label(title: { Text("Add Budget", tableName: "Money") }, icon: { Image(systemName: "plus") })
        }
        .shadowBarItem()
        .accessibilityIdentifier(MoneyAccessibilityID.budgetsAdd)
      }
    }
    .shadowScreen(.root)
    .task { await model.run() }
  }

  private func content(_ standings: BudgetStandings) -> some View {
    ScrollView {
      VStack(alignment: .leading, spacing: Spacing.space5) {
        if let failure = model.failure {
          ShadowCallout(
            Text(verbatim: failure.headline), message: failure.detail.map { Text(verbatim: $0) }, intent: .danger, identifier: MoneyAccessibilityID.budgetsFailure)
        }
        if standings.unreadableBudgets > 0 {
          ShadowCallout(
            Text("Some budgets can’t be read", tableName: "Money"),
            message: Text("They were written by a newer version of Shadow Accrue. Update the app to see them.", tableName: "Money"), intent: .warning,
            identifier: MoneyAccessibilityID.budgetsUnreadable
          )
        }
        ShadowAdaptiveColumns(minColumnWidth: MoneyLayout.columnMinWidth) {
          MoneyCard(Text("Your budgets", tableName: "Money")) {
            ForEach(standings.running) { standing in
              BudgetLink(content: BudgetRowContent(standing, locale: locale)) { await model.delete(standing.id) }
                .disabled(model.working.contains(standing.id))
            }
            if TripPlanning.offers(standings) {
              NavigationLink(value: AccrueRoute.money(.planTrip)) {
                Label(title: { Text("Plan a Trip", tableName: "Money") }, icon: { Image(systemName: "airplane") })
              }
              .accessibilityIdentifier(MoneyAccessibilityID.budgetsPlanTrip)
            }
          }
          if !standings.ended.isEmpty {
            EndedBudgets(model: model, ended: standings.ended)
          }
          if let trend = model.trend.state.value ?? nil { BudgetTrendCard(model: model, trend: trend) }
          MoneyCard(Text("Where an expense counts", tableName: "Money")) {
            MoneyProse(
              Text(
                "An expense counts in a budget of its own currency: a trip whose dates cover it, or else that currency’s monthly budget. Nothing is converted. Add a budget for each currency you keep an account in.",
                tableName: "Money"))
          }
        }
      }
      .padding(Spacing.space4)
      .frame(maxWidth: .infinity)
    }
  }
}

struct EndedBudgets: View {
  static let shownFirst = 3
  let model: BudgetsModel
  let ended: [BudgetPeriodStanding]
  @State private var showsAll = false
  @Environment(\.locale) private var locale

  static func shown<T>(_ ended: [T], showsAll: Bool) -> [T] {
    showsAll ? ended : Array(ended.prefix(shownFirst))
  }

  static func offersMore<T>(_ ended: [T], showsAll: Bool) -> Bool {
    !showsAll && ended.count > shownFirst
  }

  var body: some View {
    MoneyCard(Text("Ended trips", tableName: "Money")) {
      ForEach(Self.shown(ended, showsAll: showsAll)) { standing in
        BudgetLink(content: BudgetRowContent(standing, locale: locale)) { await model.delete(standing.id) }
          .disabled(model.working.contains(standing.id))
      }
      if Self.offersMore(ended, showsAll: showsAll) {
        Button {
          showsAll = true
        } label: {
          Text("Show \(ended.count - Self.shownFirst) Earlier", tableName: "Money")
        }
        .accessibilityIdentifier(MoneyAccessibilityID.budgetsEndedShowAll)
      }
    }
  }
}

/// A budget's row, opening its form; its menu deletes it.
private struct BudgetLink: View {
  let content: BudgetRowContent
  let delete: () async -> Bool
  @State private var isConfirmingDelete = false

  var body: some View {
    NavigationLink(value: AccrueRoute.money(.budget(content.id))) {
      BudgetRowView(content: content).contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .accessibilityIdentifier(MoneyAccessibilityID.budgetRow(content.id))
    .contextMenu {
      Button(role: .destructive) {
        isConfirmingDelete = true
      } label: {
        Label(title: { Text("Delete Budget", tableName: "Money") }, icon: { Image(systemName: "trash") })
      }
      .accessibilityIdentifier(MoneyAccessibilityID.budgetRowDelete(content.id))
    }
    .confirmationDialog(Text("Delete this budget?", tableName: "Money"), isPresented: $isConfirmingDelete, titleVisibility: .visible) {
      Button(role: .destructive) {
        Task { _ = await delete() }
      } label: {
        Text("Delete Budget", tableName: "Money")
      }
      .shadowDestructiveDialogAction()
      .accessibilityIdentifier(MoneyAccessibilityID.budgetsDeleteConfirm)
      Button(role: .cancel) {
      } label: {
        Text("Cancel", tableName: "Money")
      }
      .shadowDialogCancelAction()
      .accessibilityIdentifier(MoneyAccessibilityID.budgetsDeleteCancel)
    } message: {
      Text("Its expenses stay. They count in another budget of the same currency that covers their date, or in none until you add one.", tableName: "Money")
    }
  }
}

/// One budget: its name and pace, what it spent against its limit, and how far along it is.
struct BudgetRowView: View {
  let content: BudgetRowContent

  var body: some View {
    VStack(alignment: .leading, spacing: Spacing.space1) {
      ViewThatFits(in: .horizontal) {
        HStack(alignment: .firstTextBaseline, spacing: Spacing.space2) {
          heading
          Spacer(minLength: Spacing.space2)
          badge
        }
        VStack(alignment: .leading, spacing: Spacing.space1) {
          heading
          badge
        }
      }
      Text(verbatim: content.amount).shadowFont(.subheadline).monospacedDigit().foregroundStyle(ShadowColor.textPrimary)
      if let progress = content.progress {
        ProgressView(value: progress).progressViewStyle(.shadowMeter).tint(content.tone.meterTint)
      }
      if !content.details.isEmpty {
        Text(verbatim: content.details.joined(separator: " · ")).shadowFont(.caption).foregroundStyle(ShadowColor.textSecondary)
          .fixedSize(horizontal: false, vertical: true)
      }
    }
    .padding(.vertical, Spacing.space2)
    .accessibilityElement(children: .ignore)
    .accessibilityLabel(Text(verbatim: content.accessibilityLabel))
  }

  private var heading: some View {
    VStack(alignment: .leading, spacing: Spacing.space05) {
      Text(verbatim: content.title).shadowFont(.headline).foregroundStyle(ShadowColor.textPrimary)
      Text(verbatim: content.kind).shadowFont(.caption).foregroundStyle(ShadowColor.textSecondary)
    }
  }

  private var badge: some View {
    ShadowBadge(Text(verbatim: content.status), intent: content.tone.badgeIntent, systemImage: content.tone.symbol)
  }
}

/// Shown wherever money needs a budget before anything can be logged.
struct NoBudgetsYet: View {
  let identifier: String
  let actionIdentifier: String

  var body: some View {
    ShadowContentUnavailable(
      Text("No budgets yet", tableName: "Money"), systemImage: "chart.pie",
      message: Text("Add a budget in the currency of an account you spend from. Expenses are logged in the currencies you have a budget in.", tableName: "Money"),
      identifier: identifier
    ) {
      NavigationLink(value: AccrueRoute.money(.newBudget)) { Text("Add Budget", tableName: "Money") }
        .buttonStyle(.borderedProminent)
        .accessibilityIdentifier(actionIdentifier)
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity)
  }
}

extension BudgetTone {
  var meterTint: Color {
    switch self {
    case .neutral, .success: ShadowColor.accent
    case .warning: ShadowColor.warningSolid
    case .danger: ShadowColor.dangerSolid
    }
  }

  var badgeIntent: ShadowBadgeIntent {
    switch self {
    case .neutral: .neutral
    case .success: .success
    case .warning: .warning
    case .danger: .danger
    }
  }
}
