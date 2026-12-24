import AccrueCore
import Foundation
import ShadowAppShell
import ShadowCore
import ShadowDesignSystem
import SwiftUI

/// One goal: its ring, what it holds against its target, its forecast, and buying it, giving it up or deleting it.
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
      .buttonStyle(.shadowFilled)
      .accessibilityIdentifier(MoneyAccessibilityID.goalDeletedBack)
    }
  }
}

private struct GoalDetail: View {
  let model: GoalsModel
  let snapshot: SavingsSnapshot
  let pot: SavingsPot
  let goal: SavingsGoalRecord
  @Environment(\.locale) private var locale

  private var share: GoalShare? { pot.allocation.share(of: goal.id) }
  private var forecast: GoalForecast? { pot.forecast(of: goal.id) }
  private var isActive: Bool { goal.state == .known(.active) }
  private var isPurchased: Bool { snapshot.purchased.contains(goal.id) }

  private var waitsUntil: LocalDate? {
    guard let day = SavingsRules.buyFrom(createdOn: goal.createdOn), day > snapshot.overview.today else { return nil }
    return day
  }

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
          if let forecast, !isPurchased {
            MoneyCard(Text("Forecast", tableName: "Money")) {
              MoneyProse(Text(verbatim: snapshot.forecastLine(forecast, currency: goal.currency, locale: locale))).accessibilityIdentifier(MoneyAccessibilityID.goalForecast)
              if let need = GoalCopy.need(beside: forecast, currency: goal.currency, locale: locale) {
                Text(verbatim: need).shadowFont(.caption).monospacedDigit().foregroundStyle(ShadowColor.textSecondary)
                  .accessibilityIdentifier(MoneyAccessibilityID.goalNeed)
              }
            }
          }
          if isActive { buying }
          GoalActionButton(action: .delete) { await model.delete(goal.id) }
        }
      }
      .padding(Spacing.space4)
      .frame(maxWidth: .infinity)
    }
    .disabled(model.working.contains(goal.id))
  }

  @ViewBuilder
  private var progress: some View {
    HStack(alignment: .center, spacing: Spacing.space3) {
      GoalRing(symbol: goal.symbol, thousandths: share?.progressThousandths ?? 0)
      VStack(alignment: .leading, spacing: Spacing.space05) {
        if let share, isActive {
          Text(verbatim: GoalCopy.saved(share, locale: locale)).shadowFont(.headline).monospacedDigit()
          Text(verbatim: isPurchased ? GoalCopy.filled(share, locale: locale) : GoalCopy.amounts(share, locale: locale))
            .shadowFont(.subheadline).monospacedDigit().foregroundStyle(ShadowColor.textSecondary)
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

  private var buying: some View {
    MoneyCard(Text("Buying it", tableName: "Money")) {
      if let waitsUntil {
        MoneyProse(Text(verbatim: GoalCopy.buyFrom(waitsUntil, locale: locale))).accessibilityIdentifier(MoneyAccessibilityID.goalBuyFrom)
      } else {
        MoneyProse(
          isPurchased
            ? Text(verbatim: GoalCopy.purchased)
            : Text("When you buy it, log the purchase here to pay for it from savings. Then mark it as bought.", tableName: "Money"))
      }
      ShadowButtonRow(spacing: Spacing.space2) {
        if isPurchased {
          boughtButton.buttonStyle(.shadowFilled)
          purchaseLink.buttonStyle(.shadowBordered)
        } else {
          purchaseLink.buttonStyle(.shadowFilled)
          boughtButton.buttonStyle(.shadowBordered)
        }
        GoalActionButton(action: .stop) { await model.abandon(goal.id) }.buttonStyle(.shadowBordered)
      }
    }
  }

  private var purchaseLink: some View {
    NavigationLink(value: AccrueRoute.money(.buyGoal(goal.id))) { Text("Log the Purchase", tableName: "Money") }
      .disabled(waitsUntil != nil)
      .accessibilityIdentifier(MoneyAccessibilityID.goalLogPurchase)
  }

  private var boughtButton: some View {
    GoalActionButton(action: .bought) { await model.markBought(goal.id) }
  }
}

private enum GoalAction {
  case bought
  case stop
  case delete

  var title: Text {
    switch self {
    case .bought: Text("Mark as Bought", tableName: "Money")
    case .stop: Text("Stop Saving for This", tableName: "Money")
    case .delete: Text("Delete Goal", tableName: "Money")
    }
  }

  var question: Text {
    switch self {
    case .bought: Text("Mark this goal as bought?", tableName: "Money")
    case .stop: Text("Stop saving for this goal?", tableName: "Money")
    case .delete: Text("Delete this goal?", tableName: "Money")
    }
  }

  var consequence: Text {
    switch self {
    case .bought: Text(verbatim: GoalCopy.boughtWarning)
    case .stop: Text("What it holds goes back to savings for the goals after it. You can’t pick it up again.", tableName: "Money")
    case .delete: Text("Expenses that bought it keep their savings part, which then counts as any other draw.", tableName: "Money")
    }
  }

  var identifier: String {
    switch self {
    case .bought: MoneyAccessibilityID.goalMarkBought
    case .stop: MoneyAccessibilityID.goalSetAside
    case .delete: MoneyAccessibilityID.goalDelete
    }
  }
}

private struct GoalActionButton: View {
  let action: GoalAction
  let perform: () async -> Bool
  @State private var isConfirming = false

  var body: some View {
    button
      .accessibilityIdentifier(action.identifier)
      .shadowConfirmationDialog(action.question, isPresented: $isConfirming, titleVisibility: .visible) {
        if action == .bought {
          confirm(role: nil).shadowDialogDefaultAction()
        } else {
          confirm(role: .destructive).shadowDestructiveDialogAction()
        }
        Button(role: .cancel) {
        } label: {
          Text("Cancel", tableName: "Money")
        }
        .shadowDialogCancelAction()
        .accessibilityIdentifier(MoneyAccessibilityID.goalConfirmCancel)
      } message: {
        action.consequence
      }
  }

  @ViewBuilder
  private var button: some View {
    if action == .delete {
      Button(role: .destructive) {
        isConfirming = true
      } label: {
        action.title.frame(maxWidth: .infinity)
      }
      .buttonStyle(.shadowPlain)
    } else {
      Button {
        isConfirming = true
      } label: {
        action.title
      }
    }
  }

  private func confirm(role: ButtonRole?) -> some View {
    Button(role: role) {
      Task { _ = await perform() }
    } label: {
      action.title
    }
    .accessibilityIdentifier(MoneyAccessibilityID.goalConfirm)
  }
}
