import FolioCore
import Testing

@testable import Folio

@Suite("Dragging rows between groups", TestTimeLimit.quick)
struct RowDragTests {
  private let one = PageID.new()
  private let two = PageID.new()

  @Test func shouldLeaveAnotherGroupThanTheOneTheyAreDroppedOn() {
    let chosen = [RowPlace(row: one, group: .flag(true)), RowPlace(row: two, group: .flag(false))]
    // The list named the row in the target last, though the owner took the other one.
    #expect(LayoutActions.source(of: [one, two], taken: .flag(true), chosen: chosen, to: .flag(true)) == .flag(false))
    #expect(LayoutActions.source(of: [one, two], taken: .flag(false), chosen: chosen, to: .flag(true)) == .flag(false))
  }

  @Test func shouldLeaveTheGroupTheyWereTakenFrom() {
    let elsewhere = [RowPlace(row: .new(), group: RowGroup.Key.none)]
    #expect(LayoutActions.source(of: [one], taken: .flag(true), chosen: [RowPlace(row: one, group: .flag(false))], to: RowGroup.Key.none) == .flag(true))
    #expect(LayoutActions.source(of: [one, two], taken: .flag(true), chosen: elsewhere, to: .flag(false)) == .flag(true))
    let together = [one, two].map { RowPlace(row: $0, group: .flag(true)) }
    #expect(LayoutActions.source(of: [one, two], taken: .flag(true), chosen: together, to: .flag(true)) == .flag(true))
  }
}
