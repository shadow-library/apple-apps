import AccrueCore
import Foundation
import ShadowAppShell
import ShadowDesignSystem
import SwiftUI

struct SubscriptionsView: View {
  @State private var model: SubscriptionsModel
  @Environment(\.locale) private var locale

  init(context: AccrueScreenContext) {
    _model = State(initialValue: SubscriptionsModel(context: context))
  }

  var body: some View {
    MoneyLoadState(model.overview.state) { overview in
      content(overview)
    }
    .navigationTitle(Text(AccrueDestination.subscriptions.title))
    .shadowSubtitle(subtitle)
    .toolbar {
      ToolbarItem {
        NavigationLink(value: AccrueRoute.money(.newSubscription)) {
          Label(title: { Text("Add Subscription", tableName: "Money") }, icon: { Image(systemName: "plus") })
        }
        .shadowBarItem()
        .accessibilityIdentifier(MoneyAccessibilityID.subscriptionsAdd)
      }
    }
    .shadowScreen(.root)
    .sectionTask { [model] in await model.run() }
  }

  private var subtitle: Text {
    guard let totals = model.overview.state.value?.totals, !totals.isEmpty else { return Text(verbatim: "") }
    return Text("\(totals.reduce(0) { $0 + $1.activeCount }) active", tableName: "Money")
  }

  private func content(_ overview: SubscriptionsOverview) -> some View {
    ScrollView {
      VStack(alignment: .leading, spacing: Spacing.space5) {
        if let failure = model.failure {
          ShadowCallout(
            Text(verbatim: failure.headline), message: failure.detail.map { Text(verbatim: $0) }, intent: .danger,
            identifier: MoneyAccessibilityID.subscriptionsFailure)
        } else if let notice = model.notice {
          ShadowCallout(
            Text(verbatim: notice), intent: .success, dismiss: ShadowCalloutDismiss(Text("Dismiss", tableName: "Money")) { model.dismissNotice() },
            identifier: MoneyAccessibilityID.subscriptionsNotice
          ) {
            if model.canTakeBack { TakeBackButton(model: model, identifier: MoneyAccessibilityID.subscriptionsUndo) }
          }
        }
        ShadowAdaptiveColumns(minColumnWidth: MoneyLayout.columnMinWidth) {
          MoneyCard(Text("Recurring charges", tableName: "Money")) {
            if overview.items.isEmpty {
              MoneyProse(Text("Add one and Shadow Accrue will prepare its expense for you to confirm when the cycle comes due.", tableName: "Money"))
              NavigationLink(value: AccrueRoute.money(.newSubscription)) { Text("Add One", tableName: "Money") }
                .accessibilityIdentifier(MoneyAccessibilityID.subscriptionsAddEmpty)
            }
            ForEach(overview.totals.filter { $0.activeCount > 0 }, id: \.currency) { total in
              let monthly = MoneyText.formatted(total.monthlyMinor, total.currency, locale: locale)
              let yearly = MoneyText.formatted(total.yearlyMinor, total.currency, locale: locale)
              Text("\(monthly) a month · \(yearly) a year", tableName: "Money").shadowFont(.subheadline).monospacedDigit().foregroundStyle(ShadowColor.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier(MoneyAccessibilityID.subscriptionsTotal(total.currency.code))
            }
            ForEach(overview.items, id: \.subscription.id) { standing in
              SubscriptionRow(standing: standing, model: model)
            }
          }
          upcoming(overview)
          ForEach(overview.collisions, id: \.date) { collision in
            ShadowCallout(
              Text("Two renewals land on the same day", tableName: "Money"), message: Text(verbatim: collisionText(collision)),
              identifier: MoneyAccessibilityID.subscriptionCollision(String(collision.date.daysSinceEpoch)))
          }
          MoneyProse(Text("Nothing is ever charged for you — each cycle waits for your confirmation.", tableName: "Money"))
        }
      }
      .padding(Spacing.space4)
      .frame(maxWidth: .infinity)
    }
  }

  private func upcoming(_ overview: SubscriptionsOverview) -> some View {
    MoneyCard(Text("Next 30 days", tableName: "Money")) {
      if overview.upcoming.isEmpty {
        MoneyProse(Text("Nothing renews in the next month.", tableName: "Money"))
      }
      ForEach(overview.upcoming, id: \.self) { charge in
        UpcomingChargeRow(charge: charge, name: model.name(of: charge.subscription))
      }
    }
  }

  private func collisionText(_ collision: SubscriptionCollision) -> String {
    let names = collision.subscriptions.compactMap(model.name(of:)).formatted(.list(type: .and).locale(locale))
    let day = MoneyDates.text(collision.date, locale: locale)
    let together = collision.totals.map { MoneyText.formatted($0, locale: locale) }.formatted(.list(type: .and).locale(locale))
    return String(localized: "\(names) renew on \(day), \(together) together. Nothing is wrong — it is worth knowing before the day.", table: "Money")
  }
}

struct UpcomingChargeRow: View {
  let charge: UpcomingCharge
  let name: String?
  @Environment(\.locale) private var locale

  var body: some View {
    HStack(alignment: .firstTextBaseline) {
      VStack(alignment: .leading, spacing: Spacing.space05) {
        Text(verbatim: name ?? "").shadowFont(.subheadline)
        Text(verbatim: MoneyDates.text(charge.dueOn, locale: locale)).shadowFont(.caption).foregroundStyle(ShadowColor.textSecondary)
      }
      Spacer()
      Text(verbatim: MoneyText.formatted(charge.amount, locale: locale)).shadowFont(.subheadline).monospacedDigit()
    }
    .accessibilityElement(children: .combine)
  }
}

struct ConfirmChargeButton: View {
  let standing: SubscriptionStanding
  let model: SubscriptionsModel
  let identifier: String
  @Environment(\.locale) private var locale

  var body: some View {
    Button {
      Task { await model.confirm(standing, locale: locale) }
    } label: {
      Text("Confirm Charge", tableName: "Money")
    }
    .buttonStyle(.shadowBordered)
    .accessibilityLabel(Text("Confirm the \(standing.subscription.name) charge", tableName: "Money"))
    .accessibilityIdentifier(identifier)
  }
}

struct TakeBackButton: View {
  let model: SubscriptionsModel
  let identifier: String

  var body: some View {
    Button {
      Task { await model.takeBack() }
    } label: {
      Text("Undo", tableName: "Money")
    }
    .accessibilityIdentifier(identifier)
  }
}

private struct SubscriptionRow: View {
  let standing: SubscriptionStanding
  let model: SubscriptionsModel
  @Environment(\.locale) private var locale
  @Environment(\.dynamicTypeSize) private var dynamicTypeSize

  var body: some View {
    let subscription = standing.subscription
    VStack(alignment: .leading, spacing: Spacing.space2) {
      NavigationLink(value: AccrueRoute.money(.subscription(subscription.id))) {
        let title = Text(verbatim: subscription.name)
        if dynamicTypeSize.isAccessibilitySize {
          ShadowListRow(title: title, subtitle: Text(verbatim: meta), caption: badges, accessory: .chevron, trailing: price(alignment: .leading))
        } else {
          ShadowListRow(title: title, subtitle: Text(verbatim: meta), caption: badges, accessory: .chevron) {
            ShadowSymbolTile(systemImage: MoneyLabels.categorySymbol(subscription.category))
          } trailing: {
            price(alignment: .trailing)
          }
        }
      }
      .buttonStyle(.plain)
      .accessibilityIdentifier(MoneyAccessibilityID.subscriptionRow(subscription.id))
      if isDue || !subscription.active {
        HStack(spacing: Spacing.space2) {
          Spacer(minLength: 0)
          if isDue {
            ConfirmChargeButton(standing: standing, model: model, identifier: MoneyAccessibilityID.subscriptionRowConfirm(subscription.id))
          }
          if !subscription.active {
            Button {
              Task { await model.setActive(subscription.id, true) }
            } label: {
              Text("Resume", tableName: "Money")
            }
            .buttonStyle(.shadowBordered)
            .accessibilityIdentifier(MoneyAccessibilityID.subscriptionRowResume(subscription.id))
          }
        }
        .disabled(model.working.contains(subscription.id))
      }
    }
  }

  private func price(alignment: HorizontalAlignment) -> some View {
    let subscription = standing.subscription
    return VStack(alignment: alignment, spacing: Spacing.space05) {
      Text(verbatim: MoneyText.formatted(subscription.amountMinor, subscription.currency, locale: locale)).shadowFont(.body).monospacedDigit()
      Text(verbatim: subscription.frequency.known.map(MoneyLabels.frequency) ?? subscription.frequency.rawValue).shadowFont(.caption)
        .foregroundStyle(ShadowColor.textSecondary)
    }
  }

  private var isDue: Bool { standing.dueState == .due || standing.dueState == .overdue }

  private var badges: Text? {
    guard standing.subscription.active else { return nil }
    return MoneyLabels.dueState(standing.dueState).map { Text(verbatim: $0) }
  }

  private var meta: String {
    let subscription = standing.subscription
    let day = MoneyDates.text(standing.nextDue, locale: locale)
    let due: String =
      if !subscription.active {
        String(localized: "Paused — no renewals", table: "Money")
      } else if standing.dueState == .overdue {
        String(localized: "Was due \(day)", table: "Money")
      } else {
        String(localized: "Renews \(day)", table: "Money")
      }
    let equivalent =
      subscription.frequency == .known(.monthly)
      ? nil : String(localized: "\(MoneyText.formatted(standing.monthlyEquivalent, locale: locale)) a month", table: "Money")
    return [due, equivalent].compactMap(\.self).joined(separator: " · ")
  }
}
