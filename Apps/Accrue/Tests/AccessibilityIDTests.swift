import Foundation
import Testing

@testable import Accrue

@Suite("Accessibility identifiers", TestTimeLimit.quick)
struct AccessibilityIDTests {
  private static let areas: [(type: String, area: String, fixed: [String])] = [
    ("AskAccessibilityID", "ask", AskAccessibilityID.fixed),
    ("DataAccessibilityID", "data", DataAccessibilityID.fixed),
    ("ImportAccessibilityID", "import", ImportAccessibilityID.fixed),
    ("MoneyAccessibilityID", "money", MoneyAccessibilityID.fixed),
    ("NavigationAccessibilityID", "navigation", NavigationAccessibilityID.fixed),
    ("OnboardingAccessibilityID", "onboarding", OnboardingAccessibilityID.fixed),
    ("ReceiptsAccessibilityID", "receipts", ReceiptsAccessibilityID.fixed),
    ("RemindersAccessibilityID", "reminders", RemindersAccessibilityID.fixed),
    ("SettingsAccessibilityID", "settings", SettingsAccessibilityID.fixed),
    ("UITestAccessibilityID", "uitest", UITestAccessibilityID.fixed),
    ("VaultAccessibilityID", "vault", VaultAccessibilityID.fixed),
  ]

  private static let uuid = "3F2A9C1E-5B7D-4E60-8A12-9C4D0B6E7F31"
  private static let uuidWithRuns = "AB3F2A9C-5B7D-4E60-8A12-9C4D0B6EAB31"
  private static let sampleIDs = [UUID(uuidString: uuid)!, UUID(uuidString: uuidWithRuns)!]
  private static let sampleKeys = ["groceries", "eating_out", "2026-11-01", "star.circle", "USD"]

  private static let rows: [String] =
    [
      AskAccessibilityID.result(uuid), AskAccessibilityID.suggestion("\(uuid)-groceries-review_category"), AskAccessibilityID.history(uuid),
      DataAccessibilityID.deleteAcknowledge("permanent"), DataAccessibilityID.contentsItem("closedPeriods"),
      NavigationAccessibilityID.tab("overview"), NavigationAccessibilityID.sidebarRow("subscriptions"), NavigationAccessibilityID.toolbarLink("settings"),
      NavigationAccessibilityID.quickAddPreset(uuid),
      ImportAccessibilityID.reviewTotal("EUR"), ImportAccessibilityID.reviewBudget("EUR"),
      SettingsAccessibilityID.timeZoneRow("Europe/Berlin"),
    ] + sampleIDs.flatMap { MoneyAccessibilityID.rows(id: $0) } + sampleKeys.flatMap { MoneyAccessibilityID.rows(key: $0) }
    + sampleKeys.flatMap { key in ["essential", "not-essential"].map { MoneyAccessibilityID.categoryRowEssentialState(key, $0) } }

  @Test("should cover every area's declaring file, so a new area cannot go unchecked")
  func shouldCoverEveryArea() throws {
    let declared = try Self.sourceFiles().map(\.name).filter { $0.hasSuffix("AccessibilityID.swift") && $0 != "SharedAccessibilityID.swift" }
    #expect(Set(declared) == Set(Self.areas.map { "\($0.type).swift" }))
  }

  @Test("should declare unique identifiers across every area")
  func shouldDeclareUniqueIdentifiers() {
    let all = Self.areas.flatMap(\.fixed)
    #expect(Set(all).count == all.count)
    #expect(Set(all).isDisjoint(with: Self.rows))
  }

  @Test("should name every fixed identifier accrue.<area>.<screen>.<element> in kebab-case")
  func shouldFollowTheNamingForm() {
    for (_, area, fixed) in Self.areas {
      for id in fixed {
        #expect(id.wholeMatch(of: /accrue(\.[a-z0-9]+(-[a-z0-9]+)*){3}/) != nil, "\(id)")
        #expect(id.hasPrefix("accrue.\(area)."), "\(id)")
      }
    }
  }

  @Test("should build well-formed row identifiers from natural keys, each key its own")
  func shouldBuildWellFormedRowIdentifiers() {
    for id in Self.rows {
      #expect(id.wholeMatch(of: /accrue(\.[a-z0-9]+(-[a-z0-9]+)*){3,}/) != nil, "\(id)")
      #expect(id.contains(".row."), "\(id)")
    }
    #expect(Set(Self.rows).count == Self.rows.count)
  }

  @Test("should keep the escaped forms of the keys the money screens pass apart")
  func shouldEscapeKeysOneToOne() {
    #expect(MoneyAccessibilityID.categoryRowMenu("a_b") != MoneyAccessibilityID.categoryRowMenu("a-b"))
    #expect(MoneyAccessibilityID.goalFormSymbol("star.circle") != MoneyAccessibilityID.goalFormSymbol("star-circle"))
    #expect(MoneyAccessibilityID.goalFormSymbol("star.circle") == "accrue.money.goal-form.symbol.row.star-dot-circle")
  }

  @Test("should slug camel case, uppercase hex and separators without doubling hyphens")
  func shouldSlugKeys() {
    #expect(SharedAccessibilityID.slug("closedPeriods") == "closed-periods")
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
    for (type, _, fixed) in Self.areas {
      let declaration = try #require(files.first { $0.name == "\(type).swift" }, "\(type).swift")
      let literals = declaration.text.matches(of: /static let \w+ = "(accrue\.[^"]+)"/).map { String($0.1) }
      #expect(!literals.isEmpty, "\(type)")
      #expect(Set(literals) == Set(fixed), "\(type) differs by \(Set(literals).symmetricDifference(fixed).sorted())")
    }
  }

  @Test("should name every declared identifier from the screens' own sources, so none is declared and never attached")
  func shouldAttachEveryDeclaredIdentifierToAScreen() throws {
    let files = try Self.sourceFiles()
    let screens = files.filter { !$0.name.hasSuffix("AccessibilityID.swift") }.map(\.text).joined(separator: "\n")
    let referenced = Set(screens.matches(of: /(\w+AccessibilityID)\.(\w+)/).map { "\($0.1).\($0.2)" })
    for (type, _, _) in Self.areas {
      let declaration = try #require(files.first { $0.name == "\(type).swift" }, "\(type).swift")
      let names = Set(declaration.text.matches(of: /\n *(?:nonisolated )?static (?:let|func) (\w+)/).map { String($0.1) }).subtracting(["fixed", "rows"])
      #expect(!names.isEmpty, "\(type)")
      for name in names { #expect(referenced.contains("\(type).\(name)"), "\(type).\(name) is declared but no screen attaches it") }
    }
  }

  private static func sourceFiles() throws -> [(name: String, text: String)] {
    let sources = URL(filePath: #filePath).deletingLastPathComponent().appending(path: "../Sources").standardizedFileURL
    let enumerator = try #require(FileManager.default.enumerator(at: sources, includingPropertiesForKeys: nil))
    var files: [(name: String, text: String)] = []
    for case let url as URL in enumerator where url.pathExtension == "swift" { files.append((url.lastPathComponent, try String(contentsOf: url, encoding: .utf8))) }
    return files
  }
}
