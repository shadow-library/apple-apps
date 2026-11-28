import Foundation
import Testing

@testable import Memoir

@Suite("CoreAreasAccessibilityID", TestTimeLimit.quick)
struct CoreAreasAccessibilityIDTests {
  private static let areas: [(area: String, fixed: [String])] = [
    ("onboarding", OnboardingAccessibilityID.fixed),
    ("settings", SettingsAccessibilityID.fixed),
    ("data", DataAccessibilityID.fixed),
    ("sync", SyncAccessibilityID.fixed),
    ("vault", VaultAccessibilityID.fixed),
    ("navigation", NavigationAccessibilityID.fixed),
    ("reminders", RemindersAccessibilityID.fixed),
    ("today", TodayAccessibilityID.fixed),
    ("plan", PlanAccessibilityID.fixed),
    ("quests", QuestsAccessibilityID.fixed),
    ("hero", HeroAccessibilityID.fixed),
  ]

  private static let rows: [String] = [
    OnboardingAccessibilityID.purposePreset("habits"), OnboardingAccessibilityID.purposeProblem("empty"), OnboardingAccessibilityID.purposeModule("quests"),
    OnboardingAccessibilityID.questExample("read-pages"),
    OnboardingAccessibilityID.questStat("mind"), OnboardingAccessibilityID.scheduleDay("monday"), OnboardingAccessibilityID.strictnessOption("anchor"),
    SettingsAccessibilityID.featuresToggle("quests"), SettingsAccessibilityID.currenciesToggle("EUR"),
    SettingsAccessibilityID.timeZoneRow("Europe/Berlin"),
    DataAccessibilityID.deleteAcknowledge("permanent"), DataAccessibilityID.contentsItem("journalEntries"),
    NavigationAccessibilityID.tab("plan"), NavigationAccessibilityID.sidebarRow("planningBoard"), NavigationAccessibilityID.logHubRow("sideQuests"),
    NavigationAccessibilityID.toolbarLink("weeklyReview"), NavigationAccessibilityID.toolbarMenu("reflect"), NavigationAccessibilityID.toolbarMenuItem("history"),
    TodayAccessibilityID.comingBackCard("returner"), TodayAccessibilityID.questsRowCheck(uuid),
    TodayAccessibilityID.questsRowOpen(uuid),
    TodayAccessibilityID.questsRowActions(uuid), TodayAccessibilityID.questsRowContextActions(uuid), TodayAccessibilityID.questsRowState(uuid),
    TodayAccessibilityID.questsRowLocked(uuid), TodayAccessibilityID.questsRowUnsaved(uuid), TodayAccessibilityID.railStreak(uuid),
    TodayAccessibilityID.railUpcoming("\(uuid)-next"),
    TodayAccessibilityID.actionSheetMenu("attachReason"), TodayAccessibilityID.actionSheetStep("attachReason"), TodayAccessibilityID.actionSheetReason("tooTired"),
    PlanAccessibilityID.dayCard("2026-11-26"), PlanAccessibilityID.dayLocked("2026-11-26"), PlanAccessibilityID.dayQuest("2026-11-26-\(uuid)"),
    PlanAccessibilityID.monthCell("2026-11-26"),
    QuestsAccessibilityID.listRow(uuid), QuestsAccessibilityID.listRowLocked(uuid), QuestsAccessibilityID.detailHistory("2026-11-26"),
    QuestsAccessibilityID.builderStrictness("anchor"), QuestsAccessibilityID.builderWeekday("monday"),
    HeroAccessibilityID.crestStat("discipline"), HeroAccessibilityID.titlesCard("steadyBuilder"), HeroAccessibilityID.titlesDisplay("steadyBuilder"),
    HeroAccessibilityID.titlesDisplayed("steadyBuilder"), HeroAccessibilityID.titlesTitle("steadyBuilder"), HeroAccessibilityID.cosmeticsAction("crestOne"),
    HeroAccessibilityID.cosmeticsEquipped("crestOne"), HeroAccessibilityID.cosmeticsWithdrawn("crestOne"), HeroAccessibilityID.achievementsTile("firstStep"),
    HeroAccessibilityID.comingBackChoice("keepAQuest"), HeroAccessibilityID.comingBackIntensity("lowIntensity"), HeroAccessibilityID.comingBackIntensityStaged("lowIntensity"),
    HeroAccessibilityID.comingBackMissed(uuid),
  ]

  private static let uuid = "3F2A9C1E-5B7D-4E60-8A12-9C4D0B6E7F31"
  private static let uuidWithRuns = "AB3F2A9C-5B7D-4E60-8A12-9C4D0B6EAB31"
  private static func isWellFormed(_ id: String) -> Bool { id.wholeMatch(of: /memoir(\.[a-z0-9]+(-[a-z0-9]+)*){3,}/) != nil }

  @Test("should declare unique identifiers across every area")
  func shouldDeclareUniqueIdentifiers() {
    let all = Self.areas.flatMap(\.fixed)
    #expect(Set(all).count == all.count)
  }

  @Test("should name every fixed identifier memoir.<area>.<screen>.<element> in kebab-case")
  func shouldFollowTheNamingForm() {
    for (area, fixed) in Self.areas {
      for id in fixed {
        #expect(Self.isWellFormed(id), "\(id)")
        #expect(id.hasPrefix("memoir.\(area)."), "\(id)")
      }
    }
  }

  @Test("should build well-formed row identifiers from natural keys")
  func shouldBuildWellFormedRowIdentifiers() {
    for id in Self.rows {
      #expect(Self.isWellFormed(id), "\(id)")
      #expect(id.contains(".row."), "\(id)")
    }
  }

  @Test("should keep row identifiers distinct per key")
  func shouldKeepRowIdentifiersDistinctPerKey() {
    #expect(Set(Self.rows).count == Self.rows.count)
    #expect(TodayAccessibilityID.questsRowCheck(Self.uuid) != TodayAccessibilityID.questsRowCheck("3F2A9C1E-5B7D-4E60-8A12-9C4D0B6E7F32"))
  }

  @Test("should slug camel case, uppercase hex and separators without doubling hyphens")
  func shouldSlugKeys() {
    #expect(SharedAccessibilityID.slug("planningBoard") == "planning-board")
    #expect(SharedAccessibilityID.slug("Europe/Berlin") == "europe-berlin")
    #expect(SharedAccessibilityID.slug(Self.uuid) == Self.uuid.lowercased())
    #expect(SharedAccessibilityID.slug("Read 10 pages!") == "read-10-pages")
    #expect(SharedAccessibilityID.slug("") == "")
    #expect(SharedAccessibilityID.slug("EUR") == "eur")
    #expect(SharedAccessibilityID.slug("Etc/GMT") == "etc-gmt")
    #expect(SharedAccessibilityID.slug(Self.uuidWithRuns) == Self.uuidWithRuns.lowercased())
  }
}
