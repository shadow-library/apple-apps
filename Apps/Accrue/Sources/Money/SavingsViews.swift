import AccrueCore
import Foundation
import ShadowAppShell
import ShadowDesignSystem
import SwiftUI

/// A goal's progress ring around its symbol; whoever shows it reads the goal aloud.
struct GoalRing: View {
  let symbol: String
  let thousandths: Int

  var body: some View {
    ProgressView(value: Double(thousandths), total: 1000)
      .progressViewStyle(.shadowRing)
      .controlSize(.large)
      .overlay {
        Image(systemName: symbol).imageScale(.small).foregroundStyle(ShadowColor.textSecondary)
      }
      .accessibilityHidden(true)
  }
}

/// One active goal as a chip: its ring, its name and how much is saved, opening the goal.
struct GoalChip: View {
  let share: GoalShare
  let forecast: GoalForecast?
  @Environment(\.locale) private var locale

  var body: some View {
    NavigationLink(value: AccrueRoute.money(.goal(share.id))) {
      HStack(spacing: Spacing.space2) {
        GoalRing(symbol: share.goal.symbol, thousandths: share.progressThousandths)
        VStack(alignment: .leading, spacing: Spacing.space05) {
          Text(verbatim: share.goal.name).shadowFont(.subheadline).fontWeight(.semibold).lineLimit(2)
          Text(verbatim: GoalCopy.saved(share, locale: locale)).shadowFont(.caption).monospacedDigit().foregroundStyle(ShadowColor.textSecondary)
          if let short = GoalCopy.short(forecast, locale: locale) {
            Text(verbatim: short).shadowFont(.caption).foregroundStyle(ShadowColor.textSecondary)
          }
        }
      }
      .padding(Spacing.space2)
    }
    .buttonStyle(.shadowCard)
    .accessibilityElement(children: .combine)
    .accessibilityLabel(Text(verbatim: GoalCopy.accessibilityLabel(share, forecast: forecast, locale: locale)))
    .accessibilityAddTraits(.isLink)
    .accessibilityIdentifier(MoneyAccessibilityID.goalChip(share.id))
  }
}

/// The active goals' chips in fill order.
struct GoalChips: View {
  let pot: SavingsPot

  var body: some View {
    ShadowFlowLayout(spacing: Spacing.space2) {
      ForEach(pot.allocation.active) { share in
        GoalChip(share: share, forecast: pot.forecast(of: share.id))
      }
    }
  }
}

/// The overview's glance at savings: each currency that holds some or fills a goal, with a chip per active goal.
struct SavingsGlanceCard: View {
  let pots: [SavingsPot]

  static func shown(_ pots: [SavingsPot]) -> [SavingsPot] {
    pots.filter { $0.balance.balanceMinor != 0 || !$0.allocation.active.isEmpty }
  }

  var body: some View {
    MoneyCard(Text(AccrueDestination.savings.title)) {
      NavigationLink(value: AccrueRoute.destination(.savings)) { Text("Open", tableName: "Money") }
        .accessibilityLabel(Text("Open Savings", tableName: "Money"))
        .accessibilityIdentifier(MoneyAccessibilityID.overviewSavingsOpen)
    } content: {
      ForEach(pots) { pot in
        VStack(alignment: .leading, spacing: Spacing.space2) {
          SavingsBalanceView(balance: pot.balance).accessibilityIdentifier(MoneyAccessibilityID.overviewSavingsBalance(pot.currency.code))
          GoalChips(pot: pot)
        }
        if pot.id != pots.last?.id { Divider() }
      }
    }
  }
}

private struct SavingsBalanceView: View {
  let balance: SavingsBalance
  @Environment(\.locale) private var locale

  var body: some View {
    VStack(alignment: .leading, spacing: Spacing.space1) {
      Text(verbatim: MoneyText.formatted(balance.balanceMinor, balance.currency, locale: locale))
        .shadowFont(.title2).monospacedDigit().foregroundStyle(ShadowColor.textPrimary)
      if case .repaying(let owed) = balance.standing {
        Label {
          Text(verbatim: SavingsCopy.repaying(owed, currency: balance.currency, locale: locale))
        } icon: {
          Image(systemName: "arrow.uturn.backward.circle")
        }
        .shadowFont(.subheadline).foregroundStyle(ShadowColor.textSecondary)
      }
      Text(verbatim: SavingsCopy.available(balance, locale: locale)).shadowFont(.subheadline).monospacedDigit().foregroundStyle(ShadowColor.textPrimary)
    }
    .accessibilityElement(children: .combine)
  }
}

/// One currency's savings: what can be drawn, the pace, this month as it is going, and the last months' deposits.
struct SavingsSummary: View {
  static let shownFirst = 3

  let pot: SavingsPot
  @State private var showsAll = false
  @Environment(\.locale) private var locale

  var body: some View {
    let code = pot.currency.code
    VStack(alignment: .leading, spacing: Spacing.space3) {
      SavingsBalanceView(balance: pot.balance).accessibilityIdentifier(MoneyAccessibilityID.savingsStanding(code))
      VStack(alignment: .leading, spacing: Spacing.space1) {
        Text(verbatim: SavingsCopy.pace(pot.pace, currency: pot.currency, locale: locale)).shadowFont(.subheadline)
          .accessibilityIdentifier(MoneyAccessibilityID.savingsPace(code))
        if let projected = pot.projectedMinor {
          Text(verbatim: SavingsCopy.liveMonth(projected, currency: pot.currency, locale: locale)).shadowFont(.subheadline).foregroundStyle(ShadowColor.textSecondary)
            .accessibilityIdentifier(MoneyAccessibilityID.savingsLiveMonth(code))
        }
      }
      if !pot.history.isEmpty {
        VStack(alignment: .leading, spacing: Spacing.space1) {
          ForEach(showsAll ? pot.history.reversed() : pot.history.suffix(Self.shownFirst).reversed(), id: \.month) { month in
            let row = SavingsCopy.month(month, currency: pot.currency, locale: locale)
            HStack(alignment: .firstTextBaseline) {
              Text(verbatim: row.title).shadowFont(.subheadline)
              Spacer()
              Text(verbatim: row.amount).shadowFont(.subheadline).monospacedDigit().foregroundStyle(ShadowColor.textSecondary)
            }
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier(MoneyAccessibilityID.savingsMonth(code, month.month.description))
          }
          if !showsAll, pot.history.count > Self.shownFirst {
            Button {
              showsAll = true
            } label: {
              Text("Show \(pot.history.count - Self.shownFirst) Earlier", tableName: "Money")
            }
            .cardLinks()
            .buttonStyle(.borderless)
            .accessibilityIdentifier(MoneyAccessibilityID.savingsShowEarlier(code))
          }
        }
      }
    }
    .padding(.vertical, Spacing.space1)
  }
}
