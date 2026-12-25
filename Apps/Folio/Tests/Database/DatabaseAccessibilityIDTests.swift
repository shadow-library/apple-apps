import Testing

@testable import Folio

@Suite("Database accessibility ids", TestTimeLimit.quick)
struct DatabaseAccessibilityIDTests {
  @Test("should keep every fixed id under the area and distinct, with at least four segments")
  func shouldKeepFixedIds() {
    let fixed = DatabaseAccessibilityID.fixed
    #expect(fixed.allSatisfy { $0.hasPrefix("folio.database.") && $0.split(separator: ".").count >= 4 })
    #expect(Set(fixed).count == fixed.count)
  }

  @Test("should tell the rows of different lists apart")
  func shouldTellListsApart() {
    let rows = [
      DatabaseAccessibilityID.view("a"), DatabaseAccessibilityID.viewMenu("a"), DatabaseAccessibilityID.property("a"), DatabaseAccessibilityID.propertyMenu("a"),
      DatabaseAccessibilityID.option("a"), DatabaseAccessibilityID.optionMenu("a"), DatabaseAccessibilityID.choice("a"), DatabaseAccessibilityID.template("a"),
      DatabaseAccessibilityID.rowPanelMenu("a"), DatabaseAccessibilityID.rowPanelValue("a"), DatabaseAccessibilityID.chipFilter("a"), DatabaseAccessibilityID.chipTrial("a"),
      DatabaseAccessibilityID.chipRemoveFilter("a"), DatabaseAccessibilityID.chipRemoveTrial("a"),
      DatabaseAccessibilityID.deletedRestore("a"),
    ]
    #expect(Set(rows).count == rows.count)
    #expect(rows.allSatisfy { $0.hasPrefix("folio.database.") && $0.hasSuffix(".row.a") })
  }
}
