import AccrueCore
import Foundation
import ShadowAppShell
import ShadowDesignSystem
import SwiftUI

/// What budgets left unspent and the goals it fills: the balance and its pace, then the active goals in fill order, moved by dragging or from a row's
/// menu, and the bought and set-aside ones. Each currency has its own savings, picked at the top once there is more than one.
struct SavingsView: View {
  @State private var model: GoalsModel

  init(context: AccrueScreenContext) {
    _model = State(initialValue: GoalsModel(context: context))
  }

  var body: some View {
    MoneyLoadState(model.savings.snapshot.state) { snapshot in
      if let pot = snapshot.pot(in: model.currency) {
        SavingsList(model: model, snapshot: snapshot, pot: pot)
      } else {
        NoBudgetsYet(identifier: MoneyAccessibilityID.goalsNoBudget, actionIdentifier: MoneyAccessibilityID.goalsAddBudget)
      }
    }
    .navigationTitle(Text(AccrueDestination.savings.title))
    .toolbar {
      ToolbarItem {
        NavigationLink(value: AccrueRoute.money(shownPot.map { .newGoalIn($0.currency) } ?? .newGoal)) {
          Label(title: { Text("Add Goal", tableName: "Money") }, icon: { Image(systemName: "plus") })
        }
        .disabled(!canAddGoal)
        .shadowBarItem()
        .accessibilityIdentifier(MoneyAccessibilityID.goalsAdd)
      }
    }
    .shadowScreen(.root)
    .task { await model.run() }
  }

  private var shownPot: SavingsPot? { model.savings.value?.pot(in: model.currency) }

  private var canAddGoal: Bool {
    guard let shownPot, let snapshot = model.savings.value else { return false }
    return snapshot.canAddGoal(in: shownPot.currency)
  }
}

private struct SavingsList: View {
  @Bindable var model: GoalsModel
  let snapshot: SavingsSnapshot
  let pot: SavingsPot
  @Environment(\.locale) private var locale

  var body: some View {
    List {
      if let failure = model.failure {
        Section { MoneyFailureMessage(failure: failure, identifier: MoneyAccessibilityID.goalsFailure) }
      } else if let notice = model.notice {
        Section { Text(verbatim: GoalCopy.notice(notice)).foregroundStyle(ShadowColor.successText).accessibilityIdentifier(MoneyAccessibilityID.goalsNotice) }
      }
      Section {
        if snapshot.overview.pots.count > 1 {
          CurrencyPicker(
            currencies: snapshot.overview.pots.map(\.currency), selection: Binding(get: { pot.currency }, set: { model.currency = $0 }),
            identifier: MoneyAccessibilityID.savingsCurrency)
        }
        SavingsSummary(pot: pot)
      }
      Section {
        if pot.allocation.active.isEmpty {
          Text("Name something to save toward, and what your budget leaves unspent fills it month by month.", tableName: "Money")
            .foregroundStyle(ShadowColor.textSecondary).accessibilityIdentifier(MoneyAccessibilityID.goalsEmpty)
          if snapshot.canAddGoal(in: pot.currency) {
            NavigationLink(value: AccrueRoute.money(.newGoalIn(pot.currency))) { Text("Add a Goal", tableName: "Money") }
              .accessibilityIdentifier(MoneyAccessibilityID.goalsAddEmpty)
          }
        }
        ForEach(Array(pot.allocation.active.enumerated()), id: \.element.id) { index, share in
          GoalRow(share: share, snapshot: snapshot, pot: pot)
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
      if !pot.allocation.settled.isEmpty {
        Section {
          ForEach(pot.allocation.settled) { share in
            SettledGoalRow(goal: share.goal)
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
      .accessibilityIdentifier(MoneyAccessibilityID.goalRowFillSooner(pot.allocation.active[index].id))
    }
    if index + 1 < pot.allocation.active.count {
      Button {
        Task { await model.move(from: [index], to: index + 2) }
      } label: {
        Label(title: { Text("Fill Later", tableName: "Money") }, icon: { Image(systemName: "arrow.down") })
      }
      .accessibilityIdentifier(MoneyAccessibilityID.goalRowFillLater(pot.allocation.active[index].id))
    }
  }
}

/// An active goal: its ring, how much is saved and its forecast line, opening it.
private struct GoalRow: View {
  let share: GoalShare
  let snapshot: SavingsSnapshot
  let pot: SavingsPot
  @Environment(\.locale) private var locale
  @Environment(\.dynamicTypeSize) private var dynamicTypeSize

  var body: some View {
    let layout =
      dynamicTypeSize.isAccessibilitySize
      ? AnyLayout(VStackLayout(alignment: .leading, spacing: Spacing.space2)) : AnyLayout(HStackLayout(alignment: .top, spacing: Spacing.space3))
    let forecast = pot.forecast(of: share.id)
    NavigationLink(value: AccrueRoute.money(.goal(share.id))) {
      layout {
        GoalRing(symbol: share.goal.symbol, thousandths: share.progressThousandths)
        VStack(alignment: .leading, spacing: Spacing.space05) {
          Text(verbatim: share.goal.name).shadowFont(.headline).foregroundStyle(ShadowColor.textPrimary)
          Text(verbatim: "\(GoalCopy.saved(share, locale: locale)) · \(GoalCopy.amounts(share, locale: locale))")
            .shadowFont(.subheadline).monospacedDigit().foregroundStyle(ShadowColor.textSecondary)
          if let forecast {
            Text(verbatim: snapshot.forecastLine(forecast, currency: pot.currency, locale: locale)).shadowFont(.caption).foregroundStyle(ShadowColor.textSecondary)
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

  var body: some View {
    NavigationLink(value: AccrueRoute.money(.goal(goal.id))) {
      ShadowListRow(
        title: Text(verbatim: goal.name), subtitle: GoalCopy.state(goal).map { Text(verbatim: $0) }
      ) {
        ShadowSymbolTile(systemImage: goal.symbol, tint: .neutral)
      }
    }
    .accessibilityIdentifier(MoneyAccessibilityID.goalSettledRow(goal.id))
  }
}
