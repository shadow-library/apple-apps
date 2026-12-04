import ShadowUITesting
import XCTest

nonisolated final class CatalogShotTests: XCTestCase {
  private struct Shot {
    let component: String
    let appearance: String
    let scroll: String
    let screen: String
    let file: URL

    init?(line: Substring) {
      let fields = line.split(separator: "\t")
      guard fields.count == 5 else { return nil }
      component = String(fields[0])
      appearance = String(fields[1])
      scroll = String(fields[2])
      screen = fields[3] == "-" ? "" : String(fields[3])
      file = URL(filePath: String(fields[4]))
    }

    var launchArguments: [String] {
      let base = ["-component", component, "-appearance", appearance, "-scroll", scroll, "-capture-poll", String(CatalogShotTests.pollInterval)]
      return screen.isEmpty ? base : base + ["-screen", screen]
    }
  }

  fileprivate static let pollInterval: TimeInterval = 0.3
  private static let settler = ScreenshotSettler(interval: pollInterval, maximumPolls: 10)

  @MainActor
  func testShouldCaptureEveryShotInThePlanInLandscape() throws {
    try XCTSkipUnless(ProcessInfo.processInfo.environment["CATALOG_SHOT_PLAN"] != nil, "Set by Scripts/catalog-screenshots.sh; not a regression test")
    let planPath = try XCTUnwrap(ProcessInfo.processInfo.environment["CATALOG_SHOT_PLAN"])
    let plan = try String(contentsOfFile: planPath, encoding: .utf8).split(separator: "\n").compactMap(Shot.init(line:))
    XCTAssertFalse(plan.isEmpty)
    addTeardownBlock { @MainActor in XCUIDevice.shared.orientation = .portrait }
    XCUIDevice.shared.orientation = .landscapeLeft
    for shot in plan {
      let app = XCUIApplication()
      app.launchArguments = shot.launchArguments
      app.launch()
      XCUIDevice.shared.orientation = .landscapeLeft
      let frame = settledScreenshot()
      guard !BlankFrame.isBlank(png: frame) else {
        XCTFail("\(shot.file.lastPathComponent) stayed blank, so it was not written")
        continue
      }
      try UprightScreenshot.png(frame).write(to: shot.file)
    }
  }

  @MainActor
  private func settledScreenshot() -> Data {
    Thread.sleep(forTimeInterval: 1.5)
    return Self.settler.settle(
      capture: { XCUIScreen.main.screenshot().pngRepresentation }, sleep: { Thread.sleep(forTimeInterval: $0) }, isBlank: BlankFrame.isBlank(png:)) ?? Data()
  }
}
