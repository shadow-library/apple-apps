import ShadowUITesting
import XCTest

nonisolated final class FolioPadFlows: XCTestCase {
  @MainActor
  func testShouldWalkTheSidebarInPortrait() throws {
    try Self.sidebar(.portrait).run(in: self)
  }

  @MainActor
  func testShouldWalkTheSidebarInLandscape() throws {
    try Self.sidebar(.landscape).run(in: self)
  }

  /// The split view's own toggle carries no identifier.
  private static let systemSidebarToggle: [CoverageExemption] = [.label("Hide Sidebar"), .label("Show Sidebar")]

  @MainActor
  private static func sidebar(_ orientation: UITestOrientation) -> Flow {
    Flow(
      id: "folio.pad.sidebar-\(orientation.rawValue)", title: "The iPad's sidebar reaches every place and page (\(orientation.rawValue))", app: FolioFlows.app,
      tags: ["pad", "smoke"], launch: FolioFlows.workspace, devices: [.pad], orientation: orientation, coverageExemptions: .folio + systemSidebarToggle,
      steps: FolioTour.places + [
        Step("Open a page", expected: "Its text fits beside the sidebar.") { context in
          try context.openPage(Seeded.page("trip-plan"), titled: "Trip Plan")
        } assertions: { context in
          try context.requireInsideWindow(PageAccessibilityID.title)
          try context.requireInsideWindow(FolioRow.text(Seeded.block("trip-plan", "day-1")))
          try context.requireInsideWindow(PageAccessibilityID.options)
        },
        Step("Open a database", expected: "Its bar and its first column fit beside the sidebar.") { context in
          try context.openTasks()
        } assertions: { context in
          try context.requireInsideWindow(DatabaseAccessibilityID.newRow)
          try context.requireInsideWindow(FolioRow.cell("order-plants"))
        },
      ])
  }
}

extension FlowContext {
  fileprivate func requireInsideWindow(_ identifier: String, file: StaticString = #filePath, line: UInt = #line) throws {
    let frame = try waitFor(identifier, file: file, line: line).frame
    let window = app.windows.firstMatch.frame
    guard frame.minX >= window.minX, frame.maxX <= window.maxX else {
      throw FlowExpectationFailure("“\(identifier)” runs past the window's sides", file: file, line: line)
    }
  }
}
