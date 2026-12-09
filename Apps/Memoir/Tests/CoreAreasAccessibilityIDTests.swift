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

  private static let declaringTypes: [(type: String, fixed: [String])] = [
    ("OnboardingAccessibilityID", OnboardingAccessibilityID.fixed),
    ("SettingsAccessibilityID", SettingsAccessibilityID.fixed),
    ("DataAccessibilityID", DataAccessibilityID.fixed),
    ("SyncAccessibilityID", SyncAccessibilityID.fixed),
    ("VaultAccessibilityID", VaultAccessibilityID.fixed),
    ("NavigationAccessibilityID", NavigationAccessibilityID.fixed),
    ("RemindersAccessibilityID", RemindersAccessibilityID.fixed),
    ("TodayAccessibilityID", TodayAccessibilityID.fixed),
    ("PlanAccessibilityID", PlanAccessibilityID.fixed),
    ("QuestsAccessibilityID", QuestsAccessibilityID.fixed),
    ("HeroAccessibilityID", HeroAccessibilityID.fixed),
    ("LogAccessibilityID", LogAccessibilityID.fixed),
  ]

  private static let rows: [String] = [
    OnboardingAccessibilityID.purposePreset("habits"), OnboardingAccessibilityID.purposeProblem("empty"), OnboardingAccessibilityID.purposeModule("quests"),
    OnboardingAccessibilityID.questExample("read-pages"),
    OnboardingAccessibilityID.questStat("mind"), OnboardingAccessibilityID.scheduleDay("monday"), OnboardingAccessibilityID.strictnessOption("anchor"),
    SettingsAccessibilityID.featuresToggle("quests"), SettingsAccessibilityID.currenciesToggle("EUR"),
    SettingsAccessibilityID.timeZoneRow("Europe/Berlin"),
    DataAccessibilityID.deleteAcknowledge("permanent"), DataAccessibilityID.contentsItem("journalEntries"),
    NavigationAccessibilityID.tab("plan"), NavigationAccessibilityID.sidebarRow("planningBoard"), NavigationAccessibilityID.reflectHubRow("sideQuests"),
    NavigationAccessibilityID.toolbarLink("settings"), NavigationAccessibilityID.logSheetChoice("sideQuest"), NavigationAccessibilityID.logSheetPreset(uuid),
    TodayAccessibilityID.comingBackCard("returner"), TodayAccessibilityID.questsRowCheck(uuid),
    TodayAccessibilityID.questsRowOpen(uuid),
    TodayAccessibilityID.questsRowActions(uuid), TodayAccessibilityID.questsRowContextActions(uuid), TodayAccessibilityID.questsRowState(uuid),
    TodayAccessibilityID.questsRowLocked(uuid), TodayAccessibilityID.questsRowUnsaved(uuid), TodayAccessibilityID.railStreak(uuid),
    TodayAccessibilityID.railUpcoming("\(uuid)-next"), TodayAccessibilityID.presetsChip(uuid),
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

  @Test("should list every identifier an area declares in its fixed list, so the naming and uniqueness checks see it")
  func shouldListEveryDeclaredIdentifier() throws {
    let files = try Self.sourceFiles()
    for (type, fixed) in Self.declaringTypes {
      let declaration = try #require(files.first { $0.name == "\(type).swift" }, "\(type).swift")
      let literals = declaration.text.matches(of: /static let \w+ = "(memoir\.[^"]+)"/).map { String($0.1) }
      #expect(!literals.isEmpty, "\(type)")
      #expect(Set(literals).subtracting(fixed).isEmpty, "\(type) declares \(Set(literals).subtracting(fixed).sorted())")
    }
  }

  @Test("should name every declared identifier from the screens' own sources, so none is declared and never attached")
  func shouldAttachEveryDeclaredIdentifierToAScreen() throws {
    let files = try Self.sourceFiles()
    let screens = files.filter { !$0.name.hasSuffix("AccessibilityID.swift") }.map(\.text).joined(separator: "\n")
    let referenced = Set(screens.matches(of: /(\w+AccessibilityID)\.(\w+)/).map { "\($0.1).\($0.2)" })
    for (type, _) in Self.declaringTypes {
      let declaration = try #require(files.first { $0.name == "\(type).swift" }, "\(type).swift")
      let names = declaration.text.matches(of: /\n *(?:nonisolated )?static (?:let|func) (\w+)/).map { String($0.1) }.filter { $0 != "fixed" }
      #expect(!names.isEmpty, "\(type)")
      for name in names {
        #expect(referenced.contains("\(type).\(name)"), "\(type).\(name) is declared but no screen attaches it")
      }
    }
  }

  @Test("should keep Cosmetics the fourth Hero tab, where the UI flow taps it by position")
  @MainActor
  func shouldKeepTheCosmeticsTabPosition() {
    #expect(HeroTab.allCases.firstIndex(of: .cosmetics) == 3)
  }

  private static func sourceFiles() throws -> [(name: String, text: String)] {
    let sources = URL(filePath: #filePath).deletingLastPathComponent().appending(path: "../Sources").standardizedFileURL
    let enumerator = try #require(FileManager.default.enumerator(at: sources, includingPropertiesForKeys: nil))
    var files: [(name: String, text: String)] = []
    for case let url as URL in enumerator where url.pathExtension == "swift" { files.append((url.lastPathComponent, try String(contentsOf: url, encoding: .utf8))) }
    return files
  }
}
