import Foundation

nonisolated enum HeroAccessibilityID {
  static let screenTabs = "memoir.hero.screen.tabs"
  static let screenHalt = "memoir.hero.screen.halt"
  static let screenFailed = "memoir.hero.screen.failed"
  static let screenRetry = "memoir.hero.screen.retry"
  static let screenComingBackLink = "memoir.hero.screen.coming-back-link"
  static let screenAlertOk = "memoir.hero.screen.alert-ok"
  static let crestCard = "memoir.hero.crest.card"
  static let crestLevel = "memoir.hero.crest.level"
  static let crestCoins = "memoir.hero.crest.coins"
  static let crestHp = "memoir.hero.crest.hp"
  static let crestShields = "memoir.hero.crest.shields"
  static let overviewProgression = "memoir.hero.overview.progression"
  static let overviewMoneyCard = "memoir.hero.overview.money-card"
  static let overviewMoneyStreak = "memoir.hero.overview.money-streak"
  static let overviewDebuff = "memoir.hero.overview.debuff"
  static let overviewHomeDanger = "memoir.hero.overview.home-danger"
  static let overviewCrown = "memoir.hero.overview.crown"
  static let overviewMomentum = "memoir.hero.overview.momentum"
  static let titlesEmpty = "memoir.hero.titles.empty"
  static let titlesClear = "memoir.hero.titles.clear"
  static let cosmeticsUnlockDialogUnlock = "memoir.hero.cosmetics.unlock-dialog-unlock"
  static let cosmeticsUnlockDialogCancel = "memoir.hero.cosmetics.unlock-dialog-cancel"
  static let cosmeticsCoins = "memoir.hero.cosmetics.coins"
  static let achievementsDetail = "memoir.hero.achievements.detail"
  static let comingBackFailed = "memoir.hero.coming-back.failed"
  static let comingBackRetry = "memoir.hero.coming-back.retry"
  static let comingBackAlertOk = "memoir.hero.coming-back.alert-ok"
  static let comingBackSummary = "memoir.hero.coming-back.summary"
  static let comingBackNotNow = "memoir.hero.coming-back.not-now"
  static let comingBackNotNowCard = "memoir.hero.coming-back.not-now-card"
  static let comingBackIntensityCard = "memoir.hero.coming-back.intensity-card"
  static let overviewExperienceNote = "memoir.hero.overview.experience-note"

  static func crestStat(_ key: String) -> String { "memoir.hero.crest.stat.row.\(SharedAccessibilityID.slug(key))" }
  static func titlesCard(_ key: String) -> String { "memoir.hero.titles.card.row.\(SharedAccessibilityID.slug(key))" }
  static func titlesDisplay(_ key: String) -> String { "memoir.hero.titles.display.row.\(SharedAccessibilityID.slug(key))" }
  static func titlesDisplayed(_ key: String) -> String { "memoir.hero.titles.displayed.row.\(SharedAccessibilityID.slug(key))" }
  static func titlesTitle(_ key: String) -> String { "memoir.hero.titles.title.row.\(SharedAccessibilityID.slug(key))" }
  static func cosmeticsAction(_ key: String) -> String { "memoir.hero.cosmetics.action.row.\(SharedAccessibilityID.slug(key))" }
  static func cosmeticsEquipped(_ key: String) -> String { "memoir.hero.cosmetics.equipped.row.\(SharedAccessibilityID.slug(key))" }
  static func cosmeticsWithdrawn(_ key: String) -> String { "memoir.hero.cosmetics.withdrawn.row.\(SharedAccessibilityID.slug(key))" }
  static func achievementsTile(_ key: String) -> String { "memoir.hero.achievements.tile.row.\(SharedAccessibilityID.slug(key))" }
  static func comingBackChoice(_ key: String) -> String { "memoir.hero.coming-back.choice.row.\(SharedAccessibilityID.slug(key))" }
  static func comingBackIntensity(_ key: String) -> String { "memoir.hero.coming-back.intensity.row.\(SharedAccessibilityID.slug(key))" }
  static func comingBackIntensityStaged(_ key: String) -> String { "memoir.hero.coming-back.intensity-staged.row.\(SharedAccessibilityID.slug(key))" }
  static func comingBackMissed(_ key: String) -> String { "memoir.hero.coming-back.missed.row.\(SharedAccessibilityID.slug(key))" }

  static let fixed: [String] = [
    screenTabs,
    screenHalt,
    screenFailed,
    screenRetry,
    screenComingBackLink,
    screenAlertOk,
    crestCard,
    crestLevel,
    crestCoins,
    crestHp,
    crestShields,
    overviewProgression,
    overviewMoneyCard,
    overviewMoneyStreak,
    overviewDebuff,
    overviewHomeDanger,
    overviewCrown,
    overviewMomentum,
    titlesEmpty,
    titlesClear,
    cosmeticsUnlockDialogUnlock,
    cosmeticsUnlockDialogCancel,
    cosmeticsCoins,
    achievementsDetail,
    comingBackFailed,
    comingBackRetry,
    comingBackAlertOk,
    comingBackSummary,
    comingBackNotNow,
    comingBackNotNowCard,
    comingBackIntensityCard,
    overviewExperienceNote,
  ]
}
