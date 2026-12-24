import Testing

@testable import Folio

@Suite("Folio accessibility ids", TestTimeLimit.quick)
struct FolioAccessibilityIDTests {
  private static let areas: [(area: String, fixed: [String])] = [
    ("app", AppAccessibilityID.fixed), ("shared", SharedAccessibilityID.fixed), ("page", PageAccessibilityID.fixed), ("text", TextBlockAccessibilityID.fixed),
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
