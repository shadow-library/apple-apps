import Testing

@testable import Folio

@Suite("Folio accessibility ids", TestTimeLimit.quick)
struct FolioAccessibilityIDTests {
  private static let areas: [(area: String, fixed: [String])] = [
    ("import", ImportAccessibilityID.fixed),
    ("app", AppAccessibilityID.fixed), ("shared", SharedAccessibilityID.fixed), ("page", PageAccessibilityID.fixed), ("blocks", BlocksAccessibilityID.fixed),
    ("text", TextBlockAccessibilityID.fixed), ("database", DatabaseAccessibilityID.fixed), ("layouts", DatabaseLayoutsAccessibilityID.fixed),
    ("library", LibraryAccessibilityID.fixed), ("search", SearchAccessibilityID.fixed), ("history", HistoryAccessibilityID.fixed), ("templates", TemplatesAccessibilityID.fixed),
    ("transfer", TransferAccessibilityID.fixed),
    ("onboarding", OnboardingAccessibilityID.fixed), ("settings", SettingsAccessibilityID.fixed),
  ]

  @Test("should keep every fixed id under its area and distinct, with at least four segments")
  func shouldKeepIdsUnderTheirArea() {
    for (area, fixed) in Self.areas {
      #expect(fixed.allSatisfy { $0.hasPrefix("folio.\(area).") && $0.split(separator: ".").count >= 4 }, "\(area)")
    }
    let all = Self.areas.flatMap(\.fixed)
    #expect(Set(all).count == all.count)
  }
}
