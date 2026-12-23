import AccrueCore
import Foundation
import ShadowAppShell
import ShadowDesignSystem
import SwiftUI

/// One goal: its ring, what it holds against its target, its forecast, and buying it, setting it aside or deleting it.
struct GoalView: View {
  let id: UUID
  @State private var model: GoalsModel

  init(id: UUID, context: AccrueScreenContext) {
    self.id = id
    _model = State(initialValue: GoalsModel(context: context))
  }

  var body: some View {
    MoneyLoadState(model.savings.snapshot.state) { snapshot in
      if model.notice == .deleted {
        GoalDeleted()
      } else if let pot = snapshot.pot(holding: id), let goal = snapshot.goal(id) {
        GoalDetail(model: model, snapshot: snapshot, pot: pot, goal: goal)
      } else {
        ShadowContentUnavailable(
          Text("That goal is no longer here", tableName: "Money"), systemImage: "target",
          message: Text("It may have been deleted on another device.", tableName: "Money"),
          identifier: MoneyAccessibilityID.goalGone)
      }
    }
    .navigationTitle(Text(verbatim: model.savings.value?.goal(id)?.name ?? ""))
    .toolbar {
      if model.savings.value?.goal(id) != nil {
        ToolbarItem {
          NavigationLink(value: AccrueRoute.money(.editGoal(id))) { Text("Edit", tableName: "Money") }.shadowBarItem()
            .accessibilityIdentifier(MoneyAccessibilityID.goalEdit)
        }
      }
    }
    .shadowScreen(.pushed)
    .task { await model.run() }
  }
}

private struct GoalDeleted: View {
  @Environment(\.dismiss) private var dismiss

  var body: some View {
    ShadowContentUnavailable(
      Text(verbatim: GoalCopy.notice(.deleted)), systemImage: "trash", message: Text("Expenses that bought it keep their savings part.", tableName: "Money"),
      identifier: GoalCopy.identifier(of: .deleted)
    ) {
      Button {
        dismiss()
      } label: {
        Text("Back to Savings", tableName: "Money")
      }
      .buttonStyle(.borderedProminent)
      .accessibilityIdentifier(MoneyAccessibilityID.goalDeletedBack)
    }
  }
}

private struct GoalDetail: View {
  let model: GoalsModel
  let snapshot: SavingsSnapshot
  let pot: SavingsPot
  let goal: SavingsGoalRecord
  @State private var confirming: Confirmation?
  @Environment(\.locale) private var locale

  private enum Confirmation: Identifiable {
    case bought
    case abandon
    case delete

    var id: Self { self }
  }

  private var share: GoalShare? { pot.allocation.share(of: goal.id) }
  private var forecast: GoalForecast? { pot.forecast(of: goal.id) }
  private var isActive: Bool { goal.state == .known(.active) }

  var body: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: Spacing.space5) {
        if let failure = model.failure {
          ShadowCallout(
            Text(verbatim: failure.headline), message: failure.detail.map { Text(verbatim: $0) }, intent: .danger, identifier: MoneyAccessibilityID.goalFailure
          )
          .moneyFailureSpeech(failure)
        } else if let notice = model.notice {
          ShadowCallout(Text(verbatim: GoalCopy.notice(notice)), intent: .success, identifier: GoalCopy.identifier(of: notice))
        }
        ShadowAdaptiveColumns(minColumnWidth: MoneyLayout.columnMinWidth) {
          MoneyCard(Text("Progress", tableName: "Money")) { progress }
          if let forecast {
            MoneyCard(Text("Forecast", tableName: "Money")) {
              MoneyProse(Text(verbatim: snapshot.forecastLine(forecast, currency: goal.currency, locale: locale))).accessibilityIdentifier(MoneyAccessibilityID.goalForecast)
              if let need = forecast.need, need.perMonthMinor > 0 {
                Text(verbatim: GoalCopy.need(need, currency: goal.currency, locale: locale)).shadowFont(.caption).monospacedDigit()
                  .foregroundStyle(ShadowColor.textSecondary)
                  .accessibilityIdentifier(MoneyAccessibilityID.goalNeed)
              }
            }
          }
          actions
        }
      }
      .padding(Spacing.space4)
      .frame(maxWidth: .infinity)
    }
    .disabled(model.working.contains(goal.id))
    .confirmationDialog(confirmationTitle, isPresented: isConfirming, titleVisibility: .visible, presenting: confirming) { confirmation in
      if confirmation == .bought {
        Button {
          Task { await perform(confirmation) }
        } label: {
          Text("Mark as Bought", tableName: "Money")
        }
        .accessibilityIdentifier(MoneyAccessibilityID.goalConfirm)
      } else {
        Button(role: .destructive) {
          Task { await perform(confirmation) }
        } label: {
          confirmation == .abandon ? Text("Set Aside", tableName: "Money") : Text("Delete Goal", tableName: "Money")
        }
        .shadowDestructiveDialogAction()
        .accessibilityIdentifier(MoneyAccessibilityID.goalConfirm)
      }
      Button(role: .cancel) {
      } label: {
        Text("Cancel", tableName: "Money")
      }
      .shadowDialogCancelAction()
      .accessibilityIdentifier(MoneyAccessibilityID.goalConfirmCancel)
    } message: { confirmation in
      switch confirmation {
      case .bought: Text(verbatim: GoalCopy.boughtWarning)
      case .abandon: Text("What it holds goes back to savings for the goals after it. You can’t pick it up again.", tableName: "Money")
      case .delete: Text("Expenses that bought it keep their savings part, which then counts as any other draw.", tableName: "Money")
      }
    }
  }

  @ViewBuilder
  private var progress: some View {
    HStack(alignment: .center, spacing: Spacing.space3) {
      GoalRing(symbol: goal.symbol, thousandths: share?.progressThousandths ?? 0)
      VStack(alignment: .leading, spacing: Spacing.space05) {
        if let share, isActive {
          Text(verbatim: GoalCopy.saved(share, locale: locale)).shadowFont(.headline).monospacedDigit()
          Text(verbatim: GoalCopy.amounts(share, locale: locale)).shadowFont(.subheadline).monospacedDigit().foregroundStyle(ShadowColor.textSecondary)
        } else {
          Text(verbatim: MoneyText.formatted(goal.targetMinor, goal.currency, locale: locale)).shadowFont(.headline).monospacedDigit()
        }
        if let state = GoalCopy.state(goal) {
          ShadowBadge(Text(verbatim: state))
        }
      }
    }
    .accessibilityElement(children: .combine)
    .accessibilityIdentifier(MoneyAccessibilityID.goalProgress)
    if let share, isActive, let held = GoalCopy.held(share, locale: locale) {
      Text(verbatim: held).shadowFont(.caption).foregroundStyle(ShadowColor.textSecondary).accessibilityIdentifier(MoneyAccessibilityID.goalHeld)
    }
    if let date = GoalCopy.targetDate(goal, locale: locale) {
      Text(verbatim: date).shadowFont(.caption).foregroundStyle(ShadowColor.textSecondary).accessibilityIdentifier(MoneyAccessibilityID.goalTargetDate)
    }
  }

  @ViewBuilder
  private var actions: some View {
    if isActive {
      MoneyCard(Text("Buying it", tableName: "Money")) {
        MoneyProse(
          Text(
            "When you buy it, log the purchase here to pay for it from savings. Then mark it as bought.",
            tableName: "Money"))
        ViewThatFits(in: .horizontal) {
          HStack(spacing: Spacing.space2) { buyingButtons }
          VStack(alignment: .leading, spacing: Spacing.space2) { buyingButtons }
        }
      }
    }
    Button(role: .destructive) {
      confirming = .delete
    } label: {
      Text("Delete Goal", tableName: "Money").frame(maxWidth: .infinity)
    }
    .buttonStyle(.shadowPlain)
    .accessibilityIdentifier(MoneyAccessibilityID.goalDelete)
  }

  @ViewBuilder
  private var buyingButtons: some View {
    NavigationLink(value: AccrueRoute.money(.buyGoal(goal.id))) { Text("Log the Purchase", tableName: "Money") }
      .buttonStyle(.shadowFilled)
      .accessibilityIdentifier(MoneyAccessibilityID.goalLogPurchase)
    Button {
      confirming = .bought
    } label: {
      Text("Mark as Bought", tableName: "Money")
    }
    .buttonStyle(.shadowBordered)
    .accessibilityIdentifier(MoneyAccessibilityID.goalMarkBought)
    Button {
      confirming = .abandon
    } label: {
      Text("Set Aside", tableName: "Money")
    }
    .buttonStyle(.shadowBordered)
    .accessibilityIdentifier(MoneyAccessibilityID.goalSetAside)
  }

  private var isConfirming: Binding<Bool> {
    Binding(get: { confirming != nil }, set: { if !$0 { confirming = nil } })
  }

  private var confirmationTitle: Text {
    switch confirming {
    case .bought: Text("Mark this goal as bought?", tableName: "Money")
    case .delete: Text("Delete this goal?", tableName: "Money")
    case .abandon, nil: Text("Set this goal aside?", tableName: "Money")
    }
  }

  private func perform(_ confirmation: Confirmation) async {
    switch confirmation {
    case .bought: await model.markBought(goal.id)
    case .abandon: await model.abandon(goal.id)
    case .delete: await model.delete(goal.id)
    }
  }
}
