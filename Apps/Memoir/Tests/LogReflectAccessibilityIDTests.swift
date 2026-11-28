import Foundation
import Testing

@testable import Memoir

@Suite("Log, Reflect, Ask and Health accessibility ids", TestTimeLimit.quick)
struct LogReflectAccessibilityIDTests {
  private static let segment = "[a-z0-9]+(?:-[a-z0-9]+)*"

  private static let areas: [(area: String, fixed: [String], rows: [(String) -> String])] = [
    (
      "log", LogAccessibilityID.fixed,
      [
        LogAccessibilityID.journalMood, LogAccessibilityID.journalTool, LogAccessibilityID.journalEntry, LogAccessibilityID.meal,
        LogAccessibilityID.mealPreset, LogAccessibilityID.mealPresetMenu, LogAccessibilityID.mealPresetChip, LogAccessibilityID.mealEntryPresetChip,
        LogAccessibilityID.bodyOffer, LogAccessibilityID.bodyOfferComplete, LogAccessibilityID.bodyValue, LogAccessibilityID.bodyThresholdBadge, LogAccessibilityID.bodyEntry,
        LogAccessibilityID.bodyEntryProblem, LogAccessibilityID.bodySave, LogAccessibilityID.bodyClear, LogAccessibilityID.bodyMenu, LogAccessibilityID.weightEntry,
        LogAccessibilityID.sideQuest,
      ]
    ),
    (
      "reflect", ReflectAccessibilityID.fixed,
      [
        ReflectAccessibilityID.historyFilter, ReflectAccessibilityID.historyRow, ReflectAccessibilityID.insightsKPI, ReflectAccessibilityID.reviewStep,
        ReflectAccessibilityID.reviewKeptQuest, ReflectAccessibilityID.reviewAnswer,
      ]
    ),
    ("ask", AskAccessibilityID.fixed, [AskAccessibilityID.consent, AskAccessibilityID.result, AskAccessibilityID.suggestion, AskAccessibilityID.history]),
    ("health", HealthAccessibilityID.fixed, [HealthAccessibilityID.metric, HealthAccessibilityID.noData, HealthAccessibilityID.openSettings]),
  ]

  private static func isWellFormed(_ id: String, area: String) -> Bool {
    id.wholeMatch(of: try! Regex("memoir\\.\(area)\\.\(segment)\\.\(segment)(?:\\.\(segment))*")) != nil
  }

  @Test("should keep every fixed id unique across the four areas")
  func keepsFixedIDsUnique() {
    let all = Self.areas.flatMap(\.fixed)
    #expect(Set(all).count == all.count)
  }

  @Test("should name every fixed id memoir.<area>.<screen>.<element> in kebab-case")
  func namesFixedIDs() {
    for (area, fixed, _) in Self.areas {
      #expect(!fixed.isEmpty)
      for id in fixed { #expect(Self.isWellFormed(id, area: area), "\(id)") }
    }
  }

  @Test("should build well-formed row ids from keys with uppercase letters, underscores and dashes")
  func buildsWellFormedRowIDs() {
    for (area, _, rows) in Self.areas {
      for row in rows {
        let id = row("ABC_12-def")
        #expect(Self.isWellFormed(id, area: area), "\(id)")
        #expect(id.hasSuffix("abc-12-def"), "\(id)")
      }
    }
  }

  @Test("should give different keys different row ids")
  func separatesRowKeys() {
    for (_, _, rows) in Self.areas {
      for row in rows { #expect(row("a1") != row("b2")) }
    }
  }

  @Test("should keep a row id apart from every fixed id")
  func keepsRowsApartFromFixed() {
    let fixed = Set(Self.areas.flatMap(\.fixed))
    for (_, _, rows) in Self.areas {
      for row in rows { #expect(!fixed.contains(row("a1"))) }
    }
  }
}
