import Testing

@testable import Reader

@Suite("ReaderAccessibilityID", TestTimeLimit.quick)
struct ReaderAccessibilityIDTests {
  private static let areas: [(area: String, fixed: [String])] = [
    ("app", AppAccessibilityID.fixed),
    ("library", LibraryAccessibilityID.fixed),
    ("reader", ReaderAccessibilityID.fixed),
    ("browse", BrowseAccessibilityID.fixed),
    ("updates", UpdatesAccessibilityID.fixed),
    ("search", SearchAccessibilityID.fixed),
    ("settings", SettingsAccessibilityID.fixed),
    ("covers", CoversAccessibilityID.fixed),
    ("import", ImportAccessibilityID.fixed),
    ("storage", StorageAccessibilityID.fixed),
  ]

  @Test("should keep every fixed id under its area and distinct")
  func shouldKeepIdsUnderTheirArea() {
    for (area, fixed) in Self.areas {
      #expect(fixed.allSatisfy { $0.hasPrefix("reader.\(area).") }, "\(area)")
    }
    let all = Self.areas.flatMap(\.fixed)
    #expect(Set(all).count == all.count)
  }
}
