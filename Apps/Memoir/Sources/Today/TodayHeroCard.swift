import MemoirCore
import ShadowDesignSystem
import SwiftUI

/// `features/today/hero-card.tsx`: level and experience to the next, coins, HP, the Crown's period and momentum; with Money on, the money streak and this
/// week's logging (once there is any money activity), the saving streak, a debuff in force and Home's danger badge.
struct TodayHeroCard: View {
  private static let pipLimit = 10

  let hero: TodayHero
  let summary: DaySummary?
  let comingBack: ComingBackReason?
  let showsCrown: Bool
  var money: MoneyGameSnapshot?
  @Environment(\.locale) private var locale
  @Environment(\.dynamicTypeSize) private var dynamicTypeSize
  @ScaledMetric(relativeTo: .title2) private var crestSide = ShadowMetrics.tapTarget

  private var isLarge: Bool { dynamicTypeSize.isAccessibilitySize }

  var body: some View {
    VStack(alignment: .leading, spacing: Spacing.space3) {
      let details = VStack(alignment: .leading, spacing: Spacing.space2) {
        headline
        levelProgress
      }
      if isLarge {
        VStack(alignment: .leading, spacing: Spacing.space3) {
          crest
          details
        }
      } else {
        HStack(alignment: .top, spacing: Spacing.space3) {
          crest
          details
        }
      }
      ShadowFlowLayout(spacing: Spacing.space3) {
        if let hp = summary?.hp, hp.hpMax > 0 { hpMeter(hp) }
        if showsCrown, let crown = summary?.crown { crownText(crown) }
        if let momentum {
          Text("Momentum \(momentum)", tableName: "Today").shadowFont(.footnote).foregroundStyle(ShadowColor.textSecondary)
            .accessibilityIdentifier(TodayAccessibilityID.heroCardMomentum)
        }
        if let money { moneyLines(money) }
        ModuleLink(MemoirRoute.destination(.hero)) {
          Text("Hero", tableName: "Today")
        }
        .buttonStyle(.shadowPlain)
        .accessibilityIdentifier(TodayAccessibilityID.heroCardHeroLink)
      }
    }
    .frame(maxWidth: .infinity, alignment: .leading)
    .shadowCard()
    .accessibilityElement(children: .contain)
    .accessibilityIdentifier(TodayAccessibilityID.heroCardCard)
  }

  private var coins: some View {
    Label {
      Text(verbatim: hero.coins.formatted())
    } icon: {
      Image(systemName: "circle.hexagonpath")
    }
    .shadowFont(.subheadline)
    .foregroundStyle(ShadowColor.textSecondary)
    .accessibilityLabel(Text("\(hero.coins) coins", tableName: "Today"))
    .accessibilityIdentifier(TodayAccessibilityID.heroCardCoins)
  }

  private var headline: some View {
    ViewThatFits(in: .horizontal) {
      HStack(alignment: .firstTextBaseline) {
        title
        Spacer(minLength: Spacing.space2)
        coins
      }
      VStack(alignment: .leading, spacing: Spacing.space1) {
        title
        coins
      }
    }
  }

  private var crest: some View {
    VStack(spacing: 0) {
      Text(verbatim: hero.level.level.formatted()).shadowFont(.title2).foregroundStyle(ShadowColor.onAccent)
      Text("lvl", tableName: "Today").shadowFont(.caption2).foregroundStyle(ShadowColor.onAccent)
    }
    .fixedSize()
    .padding(Spacing.space1)
    .frame(minWidth: crestSide, minHeight: crestSide)
    .background(ShadowColor.accent, in: RoundedRectangle(cornerRadius: Radius.md, style: .continuous))
    .accessibilityElement(children: .ignore)
    .accessibilityLabel(Text("Level \(hero.level.level)", tableName: "Today"))
    .accessibilityAddTraits(.isStaticText)
    .accessibilityIdentifier(TodayAccessibilityID.heroCardLevel)
  }

  @ViewBuilder
  private var title: some View {
    if case .title(let id) = hero.name {
      Text(verbatim: Self.titleName(id)).shadowFont(.headline).foregroundStyle(ShadowColor.textPrimary)
    } else {
      Text("No title displayed", tableName: "Today").shadowFont(.subheadline).foregroundStyle(ShadowColor.textTertiary)
    }
  }

  @ViewBuilder
  private var levelProgress: some View {
    let level = hero.level
    if level.isHighestLevel {
      ProgressView(value: 1).progressViewStyle(.shadowLinear).accessibilityLabel(Text("Highest level reached", tableName: "Today"))
      Text("Highest level reached", tableName: "Today").shadowFont(.caption).foregroundStyle(ShadowColor.textSecondary)
    } else {
      ProgressView(value: Double(min(level.xpIntoLevel, level.xpForNextLevel)), total: Double(level.xpForNextLevel))
        .progressViewStyle(.shadowLinear)
        .accessibilityLabel(Text("Experience toward level \(level.level + 1)", tableName: "Today"))
      let progress = Text("\(level.xpIntoLevel.formatted()) / \(level.xpForNextLevel.formatted()) XP", tableName: "Today").monospacedDigit()
      let remaining = Text("\(max(0, level.xpForNextLevel - level.xpIntoLevel).formatted()) XP to level \(level.level + 1)", tableName: "Today")
      ViewThatFits(in: .horizontal) {
        HStack {
          progress
          Spacer(minLength: Spacing.space2)
          remaining
        }
        VStack(alignment: .leading, spacing: Spacing.space05) {
          progress
          remaining
        }
      }
      .shadowFont(.caption)
      .foregroundStyle(ShadowColor.textSecondary)
    }
  }

  private func hpMeter(_ hp: DayHP) -> some View {
    let shown = min(max(hp.hpEnd, 0), hp.hpMax)
    return HStack(spacing: Spacing.space2) {
      if hp.hpMax < Self.pipLimit {
        HStack(spacing: Spacing.space05) {
          ForEach(0..<hp.hpMax, id: \.self) { index in
            Circle().fill(index < shown ? ShadowColor.dangerSolid : ShadowColor.fillTrack).frame(width: Spacing.space2, height: Spacing.space2)
          }
        }
      } else {
        ProgressView(value: Double(shown), total: Double(hp.hpMax)).progressViewStyle(.shadowLinear).frame(width: Spacing.space10 * 2)
      }
      Text("HP \(hp.hpEnd) of \(hp.hpMax)", tableName: "Today").shadowFont(.footnote).foregroundStyle(ShadowColor.textSecondary)
    }
    .frame(minHeight: ShadowMetrics.tapTarget)
    .contentShape(Rectangle())
    .accessibilityElement(children: .ignore)
    .accessibilityLabel(Text("HP \(hp.hpEnd) of \(hp.hpMax)", tableName: "Today"))
    .accessibilityAddTraits(.isStaticText)
    .accessibilityIdentifier(TodayAccessibilityID.heroCardHp)
  }

  /// `crownProgress` (`hero-card.tsx:24-27`).
  private func crownText(_ crown: CrownWindow) -> some View {
    Group {
      switch crown.cadence {
      case .daily: Text("Crown · today · \(crown.keptPercent.formatted(.percent)) kept", tableName: "Today")
      case .weekly: Text("Crown · this week · day \(crown.dayIndex) of \(crown.dayCount) · \(crown.keptPercent.formatted(.percent)) kept", tableName: "Today")
      }
    }
    .shadowFont(.footnote)
    .foregroundStyle(ShadowColor.textSecondary)
    .accessibilityIdentifier(TodayAccessibilityID.heroCardCrown)
  }

  /// `momentumLabel` (`hero-card.tsx:18-22`): a day not yet opened is a start, and a return is framed as one; without an active quest none is shown,
  /// since momentum measures how quests are kept.
  private var momentum: String? {
    switch hero.momentum {
    case .notStarted: return String(localized: "starting", table: "Today")
    case .noActiveQuest: return nil
    case .measured(let bucket):
      if comingBack == .returner || comingBack == .recovery { return String(localized: "returning", table: "Today") }
      return switch bucket {
      case .cold: String(localized: "settling", table: "Today")
      case .steady: String(localized: "steady", table: "Today")
      case .warm: String(localized: "warm", table: "Today")
      }
    }
  }

  @ViewBuilder
  private func moneyLines(_ money: MoneyGameSnapshot) -> some View {
    let standing = money.standing
    if money.hasActivity {
      Text(verbatim: TodayMoneyCopy.streak(standing.weekStreak, week: standing.week)).shadowFont(.footnote).foregroundStyle(ShadowColor.textSecondary)
        .accessibilityIdentifier(TodayAccessibilityID.heroCardMoneyStreak)
      if let settling = standing.settlingWeek, !settling.isAccounted {
        Text(verbatim: TodayMoneyCopy.settling(settling)).shadowFont(.footnote).foregroundStyle(ShadowColor.textSecondary)
          .accessibilityIdentifier(TodayAccessibilityID.heroCardSettling)
      }
    }
    if standing.savingStreak > 0 {
      Text(verbatim: TodayMoneyCopy.savingStreak(standing.savingStreak)).shadowFont(.footnote).foregroundStyle(ShadowColor.textSecondary)
        .accessibilityIdentifier(TodayAccessibilityID.heroCardSavingStreak)
    }
    if let debuff = standing.debuff {
      ShadowBadge(Text(verbatim: TodayMoneyCopy.debuff(debuff, locale: locale)), intent: .warning, systemImage: "arrow.down.circle")
        .accessibilityIdentifier(TodayAccessibilityID.heroCardDebuff)
    }
    if let home = money.homeInDanger {
      let content = BudgetRowContent(home, locale: locale)
      ShadowBadge(Text(verbatim: TodayMoneyCopy.home(content.status)), intent: content.tone.badgeIntent, systemImage: content.tone.symbol)
        .accessibilityIdentifier(TodayAccessibilityID.heroCardHomeDanger)
    }
  }

  /// `TITLES` (`lib/data/hero.provider.ts:173-191`).
  static func titleName(_ id: TitleID) -> String {
    switch id {
    case .steadyBuilder: String(localized: "Steady Builder", table: "Today")
    case .bodyTempered: String(localized: "Body Tempered", table: "Today")
    case .wealthDisciplined: String(localized: "Wealth Disciplined", table: "Today")
    case .mindCultivated: String(localized: "Mind Cultivated", table: "Today")
    case .anchorHolder: String(localized: "Anchor Holder", table: "Today")
    case .goalKeeper: String(localized: "Goal Keeper", table: "Today")
    case .routineForged: String(localized: "Routine Forged", table: "Today")
    case .quietClimber: String(localized: "Quiet Climber", table: "Today")
    case .architect: String(localized: "Architect", table: "Today")
    case .honestPlanner: String(localized: "Honest Planner", table: "Today")
    case .reflectivePractitioner: String(localized: "Reflective Practitioner", table: "Today")
    case .restorer: String(localized: "Restorer", table: "Today")
    case .returner: String(localized: "Returner", table: "Today")
    case .comebackSteady: String(localized: "Comeback Steady", table: "Today")
    case .optionalSurplus: String(localized: "Optional Surplus", table: "Today")
    case .crossStatClimber: String(localized: "Cross-Stat Climber", table: "Today")
    case .quietYear: String(localized: "Quiet Year", table: "Today")
    }
  }
}
