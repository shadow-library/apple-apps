import ShadowCore
import ShadowUITesting
import XCTest

enum ReaderFlows {
  static let app = "Reader"
  static let empty = UITestLaunch(scenario: "empty")
  static let welcome = UITestLaunch(scenario: "welcome")
  static let library = UITestLaunch(scenario: "library")
  static let catalog = UITestLaunch(scenario: "catalog")
  static let updateAvailable = UITestLaunch(scenario: "update-available")
  static let importReview = UITestLaunch(scenario: "import-review")

  static let glassStair = "the-glass-stair"
  static let harborLights = "harbor-lights"
  static let lanternKeeper = "the-lantern-keeper"

  /// The text view carries the id, but iOS exposes each paragraph of the novel as a bare text view beside it, outside its subtree.
  static let chapterText: [CoverageExemption] = [.role(.textView)]
}

extension FlowContext {
  static let negativeTimeout: TimeInterval = 8

  func exists(_ identifier: String) -> Bool { element(identifier).exists }

  func waitUntil(_ description: String, timeout: TimeInterval = FlowContext.defaultTimeout, file: StaticString = #filePath, line: UInt = #line, _ condition: () -> Bool)
    throws
  {
    let deadline = Date().addingTimeInterval(timeout)
    while Date() < deadline {
      if condition() { return }
      RunLoop.current.run(until: Date().addingTimeInterval(0.25))
    }
    guard condition() else { throw FlowExpectationFailure("Timed out after \(Int(timeout)) s waiting for \(description)", file: file, line: line) }
  }

  func requirePresent(_ identifier: String, because reason: String, file: StaticString = #filePath, line: UInt = #line) throws {
    try waitUntil("“\(identifier)” to be present (\(reason))", file: file, line: line) { self.exists(identifier) }
  }

  func requireAbsent(_ identifier: String, because reason: String, file: StaticString = #filePath, line: UInt = #line) throws {
    try waitUntil("“\(identifier)” to be absent (\(reason))", timeout: Self.negativeTimeout, file: file, line: line) { !self.exists(identifier) }
  }

  /// A catalog row's id names its source's random id, so it is found by its start and the novel at its end.
  func catalogRow(_ base: String, novel: String) -> XCUIElement {
    app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH %@ AND identifier ENDSWITH %@", "\(base).row.", "-\(novel)")).firstMatch
  }

  func tapCatalogRow(_ base: String, novel: String, because reason: String, file: StaticString = #filePath, line: UInt = #line) throws {
    let row = catalogRow(base, novel: novel)
    try waitUntil("the catalog row for \(novel) to be hittable (\(reason))", file: file, line: line) { row.exists && row.isHittable }
    row.tap()
  }

  /// The section's tab on iPhone, its sidebar row on iPad and the Mac.
  func open(_ section: String, file: StaticString = #filePath, line: UInt = #line) throws {
    let tab = element(AppAccessibilityID.tab(section))
    if tab.waitForExistence(timeout: 5) {
      tab.tap()
      return
    }
    try tap(AppAccessibilityID.sidebarRow(section), file: file, line: line)
  }
}
