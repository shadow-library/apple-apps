import AccrueCore
import Foundation
import ShadowAppShell
import ShadowDesignSystem
import SwiftUI

/// What budgets left unspent and the goals it fills: the balance and its pace, then the active goals in fill order, moved by dragging or from a row's
/// menu, any active in another currency, and the bought and set-aside ones.
struct SavingsView: View {
  @State private var model: GoalsModel

  init(context: AccrueScreenContext) {
    _model = State(initialValue: GoalsModel(context: context))
  }

  var body: some View {
    MoneyLoadState(model.savings.snapshot.state) { snapshot in
      if let snapshot {
        SavingsList(model: model, snapshot: snapshot)
      } else {
        SavingsNoCurrency()
      }
    }
    .navigationTitle(Text(AccrueDestination.savings.title))
    .toolbar {
      ToolbarItem {
        NavigationLink(value: AccrueRoute.money(.newGoal)) {
          Label(title: { Text("Add Goal", tableName: "Money") }, icon: { Image(systemName: "plus") })
        }
        .disabled(!(model.savings.value?.canAddGoal ?? false))
        .shadowBarItem()
        .accessibilityIdentifier(MoneyAccessibilityID.goalsAdd)
      }
    }
    .shadowScreen(.root)
    .task { await model.run() }
  }
}

struct SavingsNoCurrency: View {
  var body: some View {
    ShadowContentUnavailable(
      Text("No home currency yet", tableName: "Money"), systemImage: "target",
      message: Text("Savings are kept in your home currency. Choose it in Settings, under Money.", tableName: "Money"),
      identifier: MoneyAccessibilityID.goalsNoCurrency)
  }
}

private struct SavingsList: View {
  let model: GoalsModel
  let snapshot: SavingsSnapshot
  @Environment(\.locale) private var locale

  var body: some View {
    List {
      if let failure = model.failure {
        Section { MoneyFailureMessage(failure: failure, identifier: MoneyAccessibilityID.goalsFailure) }
      } else if let notice = model.notice {
        Section { Text(verbatim: GoalCopy.notice(notice)).foregroundStyle(ShadowColor.successText).accessibilityIdentifier(MoneyAccessibilityID.goalsNotice) }
      }
      Section {
        SavingsSummary(overview: snapshot.overview)
      }
      Section {
        if snapshot.active.isEmpty {
          Text("Name something to save toward, and what your budgets leave unspent fills it month by month.", tableName: "Money")
            .foregroundStyle(ShadowColor.textSecondary).accessibilityIdentifier(MoneyAccessibilityID.goalsEmpty)
          if snapshot.canAddGoal {
            NavigationLink(value: AccrueRoute.money(.newGoal)) { Text("Add a Goal", tableName: "Money") }
              .accessibilityIdentifier(MoneyAccessibilityID.goalsAddEmpty)
          }
        }
        ForEach(Array(snapshot.active.enumerated()), id: \.element.id) { index, share in
          GoalRow(share: share, snapshot: snapshot)
            .contextMenu { moveActions(index) }
            .accessibilityActions { moveActions(index) }
            .disabled(model.working.contains(share.id))
        }
        .onMove { sources, destination in Task { await model.move(from: sources, to: destination) } }
      } header: {
        Text("Goals filling now", tableName: "Money").foregroundStyle(ShadowColor.textSecondary)
      } footer: {
        Text(verbatim: GoalCopy.limit(SavingsRules.maximumActiveGoals)).listFooter()
      }
      if !snapshot.otherCurrencyActive.isEmpty {
        Section {
          ForEach(snapshot.otherCurrencyActive, id: \.id) { goal in
            SettledGoalRow(goal: goal, home: snapshot.home)
          }
        } header: {
          Text("In another currency", tableName: "Money").foregroundStyle(ShadowColor.textSecondary)
        } footer: {
          Text(
            "Made in another currency while two devices disagreed on yours, so it doesn’t fill. It still counts as one of your goals; buy it or set it aside.",
            tableName: "Money"
          ).listFooter()
        }
      }
      if !snapshot.settled.isEmpty {
        Section {
          ForEach(snapshot.settled, id: \.id) { goal in
            SettledGoalRow(goal: goal, home: snapshot.home)
          }
        } header: {
          Text("Done and set aside", tableName: "Money").foregroundStyle(ShadowColor.textSecondary)
        }
      }
    }
  }

  @ViewBuilder
  private func moveActions(_ index: Int) -> some View {
    if index > 0 {
      Button {
        Task { await model.move(from: [index], to: index - 1) }
      } label: {
        Label(title: { Text("Fill Sooner", tableName: "Money") }, icon: { Image(systemName: "arrow.up") })
      }
      .accessibilityIdentifier(MoneyAccessibilityID.goalRowFillSooner(snapshot.active[index].id))
    }
    if index + 1 < snapshot.active.count {
      Button {
        Task { await model.move(from: [index], to: index + 2) }
      } label: {
        Label(title: { Text("Fill Later", tableName: "Money") }, icon: { Image(systemName: "arrow.down") })
      }
      .accessibilityIdentifier(MoneyAccessibilityID.goalRowFillLater(snapshot.active[index].id))
    }
  }
}

/// An active goal: its ring, how much is saved and its forecast line, opening it.
private struct GoalRow: View {
  let share: GoalShare
  let snapshot: SavingsSnapshot
  @Environment(\.locale) private var locale
  @Environment(\.dynamicTypeSize) private var dynamicTypeSize

  var body: some View {
    let layout =
      dynamicTypeSize.isAccessibilitySize
      ? AnyLayout(VStackLayout(alignment: .leading, spacing: Spacing.space2)) : AnyLayout(HStackLayout(alignment: .top, spacing: Spacing.space3))
    let forecast = snapshot.overview.forecast(of: share.id)
    NavigationLink(value: AccrueRoute.money(.goal(share.id))) {
      layout {
        GoalRing(symbol: share.goal.symbol, thousandths: share.progressThousandths)
        VStack(alignment: .leading, spacing: Spacing.space05) {
          Text(verbatim: share.goal.name).shadowFont(.headline).foregroundStyle(ShadowColor.textPrimary)
          Text(verbatim: "\(GoalCopy.saved(share, locale: locale)) · \(GoalCopy.amounts(share, locale: locale))")
            .shadowFont(.subheadline).monospacedDigit().foregroundStyle(ShadowColor.textSecondary)
          if let forecast {
            Text(verbatim: snapshot.forecastLine(forecast, locale: locale)).shadowFont(.caption).foregroundStyle(ShadowColor.textSecondary)
              .fixedSize(horizontal: false, vertical: true)
          }
        }
      }
      .padding(.vertical, Spacing.space1)
    }
    .accessibilityElement(children: .combine)
    .accessibilityAddTraits(.isButton)
    .accessibilityIdentifier(MoneyAccessibilityID.goalRow(share.id))
  }
}

private struct SettledGoalRow: View {
  let goal: SavingsGoalRecord
  let home: CurrencyCode

  var body: some View {
    NavigationLink(value: AccrueRoute.money(.goal(goal.id))) {
      ShadowListRow(
        title: Text(verbatim: goal.name), subtitle: GoalCopy.state(goal, home: home).map { Text(verbatim: $0) }
      ) {
        ShadowSymbolTile(systemImage: goal.symbol, tint: .neutral)
      }
    }
    .accessibilityIdentifier(MoneyAccessibilityID.goalSettledRow(goal.id))
  }
}
