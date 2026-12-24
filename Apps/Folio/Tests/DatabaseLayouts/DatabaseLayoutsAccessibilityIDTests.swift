import FolioCore
import Testing

@testable import Folio

@Suite("Accessibility ids of the database layouts", TestTimeLimit.quick)
struct DatabaseLayoutsAccessibilityIDTests {
  @Test("should keep every fixed id under the area and distinct, with four segments")
  func shouldKeepFixedIds() {
    let fixed = DatabaseLayoutsAccessibilityID.fixed
    #expect(fixed.allSatisfy { $0.hasPrefix("folio.layouts.") && $0.split(separator: ".").count == 4 })
    #expect(Set(fixed).count == fixed.count)
  }

  @Test("should give the same row another id in every place it has, and tell rows and groups apart")
  func shouldKeepRowIdsApart() {
    let rows = [PageID.new(), PageID.new()]
    let builders: [(PageID) -> String] = [
      { DatabaseLayoutsAccessibilityID.tableRowHandle($0) }, { DatabaseLayoutsAccessibilityID.tableRowMenu($0) }, { DatabaseLayoutsAccessibilityID.tableOpen($0) },
      { DatabaseLayoutsAccessibilityID.listRow($0) }, { DatabaseLayoutsAccessibilityID.listOpen($0) }, { DatabaseLayoutsAccessibilityID.calendarBar($0) },
      { DatabaseLayoutsAccessibilityID.calendarListRow($0) }, { DatabaseLayoutsAccessibilityID.calendarPlace($0) }, { DatabaseLayoutsAccessibilityID.timelineRow($0) },
      { DatabaseLayoutsAccessibilityID.timelineBar($0) }, { DatabaseLayoutsAccessibilityID.timelineJump($0) }, { DatabaseLayoutsAccessibilityID.card($0) },
    ]
    let ids = rows.flatMap { row in builders.map { $0(row) } }
    #expect(Set(ids).count == ids.count && ids.allSatisfy { $0.hasPrefix("folio.layouts.") && $0.contains(".row.") })
    let groups = [RowGroup.Key.none, .flag(true), .option(.new())].map { DatabaseLayoutsAccessibilityID.tableGroup($0) }
    #expect(Set(groups).count == 3 && DatabaseLayoutsAccessibilityID.tableNewRow(nil) != DatabaseLayoutsAccessibilityID.tableNewRow(RowGroup.Key.none))
  }
}
