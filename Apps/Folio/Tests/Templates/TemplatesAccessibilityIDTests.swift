import FolioCore
import Foundation
import Testing

@testable import Folio

@Suite("Templates accessibility ids", TestTimeLimit.quick)
struct TemplatesAccessibilityIDTests {
  @Test("should keep every fixed id under the area and distinct, with at least four segments")
  func shouldKeepIdsUnderTheArea() {
    let fixed = TemplatesAccessibilityID.fixed
    #expect(fixed.allSatisfy { $0.hasPrefix("folio.templates.") && $0.split(separator: ".").count >= 4 })
    #expect(Set(fixed).count == fixed.count)
  }

  @Test func shouldTellTheTwoRowsOfARecentTemplateApart() {
    let choice = TemplateChoice.own(TemplateID(UUID()))
    #expect(TemplatesAccessibilityID.pickerRow(choice, in: .recent) != TemplatesAccessibilityID.pickerRow(choice, in: .own))
    #expect(TemplatesAccessibilityID.pickerRow(.gallery(.recipe), in: .gallery) == "folio.templates.picker.entry.row.recipe")
  }
}
