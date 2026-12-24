import AccrueCore
import Foundation
import ShadowAppShell
import ShadowDesignSystem
import SwiftUI

/// What closed months added and the goals it fills: the balance and its pace, then the active goals in fill order, moved by dragging or from a row's
/// menu, and the bought and stopped ones. Each currency has its own savings, one under the other.
struct SavingsView: View {
  @State private var model: GoalsModel

  init(context: AccrueScreenContext) {
    _model = State(initialValue: GoalsModel(context: context))
  }

  var body: some View {
    MoneyLoadState(model.savings.snapshot.state) { snapshot in
      if snapshot.overview.pots.isEmpty {
        NoBudgetsYet(identifier: MoneyAccessibilityID.goalsNoBudget, actionIdentifier: MoneyAccessibilityID.goalsAddBudget)
      } else {
        SavingsList(model: model, snapshot: snapshot)
      }
    }
    .navigationTitle(Text(AccrueDestination.savings.title))
    .toolbar {
      ToolbarItem {
        NavigationLink(value: AccrueRoute.money(.newGoal)) {
          Label(title: { Text("Add Goal", tableName: "Money") }, icon: { Image(systemName: "plus") })
        }
        .disabled(model.savings.value?.goalCurrencies.isEmpty != false)
        .shadowBarItem()
        .accessibilityIdentifier(MoneyAccessibilityID.goalsAdd)
      }
    }
    .shadowScreen(.root)
    .sectionTask { [model] in await model.run() }
  }
}

private struct SavingsList: View {
  let model: GoalsModel
  let snapshot: SavingsSnapshot
  @Environment(\.locale) private var locale

  var body: some View {
    let pots = snapshot.overview.pots
    List {
      if let failure = model.failure {
        Section { MoneyFailureMessage(failure: failure, identifier: MoneyAccessibilityID.goalsFailure) }
      } else if let notice = model.notice {
        Section { Text(verbatim: GoalCopy.notice(notice)).foregroundStyle(ShadowColor.successText).accessibilityIdentifier(MoneyAccessibilityID.goalsNotice) }
      }
      ForEach(pots) { pot in
        Section {
          SavingsSummary(pot: pot)
        } header: {
          if pots.count > 1 {
            Text(verbatim: MoneyText.currencyName(pot.currency, locale: locale)).shadowFont(.headline).foregroundStyle(ShadowColor.textPrimary)
          }
        } footer: {
          Text(verbatim: SavingsCopy.borrowing(pot.balance, locale: locale)).listFooter()
            .accessibilityIdentifier(MoneyAccessibilityID.savingsBorrowing(pot.currency.code))
        }
        goals(of: pot)
      }
      let settled = pots.flatMap(\.allocation.settled)
      if !settled.isEmpty {
        Section {
          ForEach(settled) { share in
            SettledGoalRow(goal: share.goal)
          }
        } header: {
          Text("Bought and stopped", tableName: "Money").foregroundStyle(ShadowColor.textSecondary)
        }
      }
      Section {
      } footer: {
        Text(verbatim: SavingsCopy.explanation).listFooter()
      }
    }
  }

  private func goals(of pot: SavingsPot) -> some View {
    Section {
      if pot.allocation.active.isEmpty, snapshot.canAddGoal(in: pot.currency) {
        NavigationLink(value: AccrueRoute.money(.newGoalIn(pot.currency))) { Text("Add a Goal", tableName: "Money") }
          .accessibilityIdentifier(MoneyAccessibilityID.goalsAddEmpty(pot.currency.code))
      }
      ForEach(Array(pot.allocation.active.enumerated()), id: \.element.id) { index, share in
        GoalRow(share: share, snapshot: snapshot, pot: pot)
          .contextMenu { moveActions(index, in: pot).shadowMenuContent() }
          .accessibilityActions { moveActions(index, in: pot) }
          .disabled(model.working.contains(share.id))
      }
      .onMove { sources, destination in Task { await model.move(in: pot.currency, from: sources, to: destination) } }
    } header: {
      Text("Goals", tableName: "Money").foregroundStyle(ShadowColor.textSecondary)
    } footer: {
      if pot.allocation.active.count > 1 {
        ShadowSectionFooter(Text(verbatim: GoalCopy.fillOrder)).accessibilityIdentifier(MoneyAccessibilityID.savingsOrderNote)
      }
    }
  }

  @ViewBuilder
  private func moveActions(_ index: Int, in pot: SavingsPot) -> some View {
    if index > 0 {
      Button {
        Task { await model.move(in: pot.currency, from: [index], to: index - 1) }
      } label: {
        Label(title: { Text("Fill Sooner", tableName: "Money") }, icon: { Image(systemName: "arrow.up") })
      }
      .accessibilityIdentifier(MoneyAccessibilityID.goalRowFillSooner(pot.allocation.active[index].id))
    }
    if index + 1 < pot.allocation.active.count {
      Button {
        Task { await model.move(in: pot.currency, from: [index], to: index + 2) }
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
          Text(verbatim: GoalCopy.filled(share, locale: locale))
            .shadowFont(.subheadline).monospacedDigit().foregroundStyle(ShadowColor.textSecondary)
            .accessibilityLabel(Text(verbatim: "\(GoalCopy.saved(share, locale: locale)), \(GoalCopy.amounts(share, locale: locale))"))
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
