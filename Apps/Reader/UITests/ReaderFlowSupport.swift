import ImageIO
import ShadowCore
import ShadowUITesting
import XCTest

enum ReaderFlows {
  static let app = "Reader"
  static let empty = UITestLaunch(scenario: "empty")
  static let welcome = UITestLaunch(scenario: "welcome")
  static let library = UITestLaunch(scenario: "library")
  static let darkLibrary = UITestLaunch(scenario: "library", appearance: .dark)
  static let catalog = UITestLaunch(scenario: "catalog")
  static let updateAvailable = UITestLaunch(scenario: "update-available")
  static let importReview = UITestLaunch(scenario: "import-review")
  static let movedCatalogs = UITestLaunch(scenario: "moved-catalogs")
  static let richContent = UITestLaunch(scenario: "rich-content")
  static let heldDownload = UITestLaunch(scenario: "held-download")

  static let glassStair = "the-glass-stair"
  static let harborLights = "harbor-lights"
  static let lanternKeeper = "the-lantern-keeper"
  static let emberLedger = "the-ember-ledger"
  static let tideArchive = "the-tide-archive"

  /// The text view carries the id, but iOS exposes each paragraph of the novel as a bare text view beside it, outside its subtree.
  static let chapterText: [CoverageExemption] = [.role(.textView)]
  /// The button iOS puts beside an active `.searchable` field to end the search; the system gives it no identifier.
  static let activeSearch: [CoverageExemption] = [.label("Close")]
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

  func requireEnabled(_ isEnabled: Bool, _ identifier: String, because reason: String, file: StaticString = #filePath, line: UInt = #line) throws {
    try waitUntil("\(identifier) to be \(isEnabled ? "enabled" : "disabled") (\(reason))", timeout: Self.negativeTimeout, file: file, line: line) {
      self.element(identifier).isEnabled == isEnabled
    }
  }

  /// A catalog row's id names its source's random id, so it is found by its start and the novel at its end.
  func catalogRow(_ base: String, novel: String) -> XCUIElement {
    app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH %@ AND identifier ENDSWITH %@", "\(base).row.", "-\(novel)")).firstMatch
  }

  func tapCatalogRow(_ base: String, novel: String, because reason: String, file: StaticString = #filePath, line: UInt = #line) throws {
    let row = catalogRow(base, novel: novel)
    for _ in 0..<Self.lazyScrolls where !row.waitForExistence(timeout: 2) { app.swipeUp() }
    try waitUntil("the catalog row for \(novel) to exist (\(reason))", file: file, line: line) { row.exists }
    try reveal(row.identifier, file: file, line: line).tap()
  }

  func openBookDetails(of novel: String, file: StaticString = #filePath, line: UInt = #line) throws {
    try tap(LibraryAccessibilityID.options(novel: novel), file: file, line: line)
    try tap(LibraryAccessibilityID.optionsDetails, file: file, line: line)
    try waitForAbsence(LibraryAccessibilityID.optionsClose, file: file, line: line)
    try waitFor(LibraryAccessibilityID.novelSection, file: file, line: line)
  }

  /// A lazy list builds a row only once it nears the screen, so a row far down at a large text size exists only after scrolling towards it.
  static let lazyScrolls = 6

  /// An item of an open menu. A menu taller than the screen scrolls inside itself, which `reveal` cannot drive, and builds an item only near the screen.
  func tapMenuItem(_ identifier: String, file: StaticString = #filePath, line: UInt = #line) throws {
    let item = element(identifier)
    try waitUntil("an open menu", file: file, line: line) { app.collectionViews.firstMatch.exists }
    for _ in 0..<Self.lazyScrolls where !(item.waitForExistence(timeout: 1) && item.isHittable) { app.collectionViews.firstMatch.swipeUp() }
    try tap(identifier, file: file, line: line)
  }

  static let macBackButton = "chevron.backward"

  /// The system's back button: in the phone's navigation bar, and in the Mac window's toolbar, where SwiftUI names it after its symbol.
  func goBack(file: StaticString = #filePath, line: UInt = #line) throws {
    let back = device.choose(phone: app.navigationBars.buttons.matching(identifier: "BackButton"), mac: app.toolbars.buttons.matching(identifier: Self.macBackButton))
      .firstMatch
    guard back.waitForExistence(timeout: 5) else { throw FlowExpectationFailure("No back button is on screen", file: file, line: line) }
    back.tapOrClick()
  }

  /// A segmented picker's segments take its identifier, so they are chosen by position.
  func chooseSegment(_ index: Int, of identifier: String, file: StaticString = #filePath, line: UInt = #line) throws {
    let picker = app.segmentedControls[identifier]
    let radio = app.radioGroups[identifier]
    try waitUntil("the “\(identifier)” picker", file: file, line: line) { picker.exists || radio.exists }
    let segment = picker.exists ? picker.buttons.element(boundBy: index) : radio.radioButtons.element(boundBy: index)
    segment.tapOrClick()
  }

  func firstRow(startingWith prefix: String) -> XCUIElement {
    app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH %@", prefix)).firstMatch
  }

  func tapFirstRow(startingWith prefix: String, file: StaticString = #filePath, line: UInt = #line) throws {
    let row = firstRow(startingWith: prefix)
    try waitUntil("a row starting “\(prefix)” to be hittable", file: file, line: line) { row.exists && row.isHittable }
    row.tapOrClick()
  }

  /// A tap in the middle of the page shows the reading controls; it is a no-op while they already show.
  func showReaderControls(file: StaticString = #filePath, line: UInt = #line) throws {
    if exists(ReaderAccessibilityID.contents) { return }
    app.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
    try waitFor(ReaderAccessibilityID.contents, file: file, line: line)
  }

  /// After a screenshot in large text, iOS still reports the taller navigation bar over the filters, though a touch reaches them.
  func tapFilter(_ identifier: String) throws {
    try waitFor(identifier)
    app.descendants(matching: .any)[identifier].firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
  }

  /// Drags the page by a part of the screen's height and lets go only once it rests, so the page never flies on.
  func pullPage(by share: CGFloat) {
    let window = app.windows.firstMatch
    let start = window.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: share < 0 ? 0.75 : 0.25))
    let end = window.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: (share < 0 ? 0.75 : 0.25) + share))
    start.press(forDuration: 0.05, thenDragTo: end, withVelocity: .default, thenHoldForDuration: 1)
  }

  /// Drags a sheet by its header to its tallest height.
  func growSheet(from identifier: String, file: StaticString = #filePath, line: UInt = #line) throws {
    let window = app.windows.firstMatch
    let header = element(identifier)
    try waitUntil("the sheet’s header", file: file, line: line) { header.exists }
    let start = window.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: window.frame.midX, dy: header.frame.midY))
    start.press(forDuration: 0.1, thenDragTo: window.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.05)))
    try waitUntil("the sheet to reach the top", file: file, line: line) { header.frame.midY < window.frame.height / 4 }
  }

  /// The system draws a sheet's background, which no element describes, so only the pixels tell a light sheet from a dark one.
  func requireScreen(_ appearance: UITestLaunchOptions.Appearance, because reason: String, file: StaticString = #filePath, line: UInt = #line) throws {
    try waitUntil("a \(appearance.rawValue) screen (\(reason))", timeout: Self.negativeTimeout, file: file, line: line) {
      switch appearance {
      case .light: self.averageBrightness() > 0.7
      case .dark: self.averageBrightness() < 0.3
      }
    }
  }

  private func averageBrightness() -> Double {
    guard let source = CGImageSourceCreateWithData(app.windows.firstMatch.screenshot().pngRepresentation as CFData, nil),
      let image = CGImageSourceCreateImageAtIndex(source, 0, nil)
    else { return 0 }
    let side = 32
    var pixels = [UInt8](repeating: 0, count: side * side)
    pixels.withUnsafeMutableBytes { buffer in
      let context = CGContext(
        data: buffer.baseAddress, width: side, height: side, bitsPerComponent: 8, bytesPerRow: side, space: CGColorSpaceCreateDeviceGray(),
        bitmapInfo: CGImageAlphaInfo.none.rawValue)
      context?.draw(image, in: CGRect(x: 0, y: 0, width: side, height: side))
    }
    return pixels.reduce(0) { $0 + Double($1) } / Double(pixels.count) / 255
  }

  func searchFor(_ text: String, file: StaticString = #filePath, line: UInt = #line) throws {
    let field = app.searchFields.firstMatch
    try waitUntil("the search field", file: file, line: line) { field.exists }
    field.tapOrClick()
    field.typeText(text)
  }

  /// The section's tab on iPhone, its sidebar row on iPad and the Mac.
  func open(_ section: String, file: StaticString = #filePath, line: UInt = #line) throws {
    let tab = element(AppAccessibilityID.tab(section))
    if tab.waitForExistence(timeout: 5) {
      tab.tapOrClick()
      return
    }
    try tap(AppAccessibilityID.sidebarRow(section), file: file, line: line)
  }
}
