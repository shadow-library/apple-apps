import ShadowUITesting
import XCTest

nonisolated final class MemoirSettingsWindowFlows: XCTestCase {
  /// SwiftUI applies no `Tab` identifier to the Settings window's toolbar buttons, so they are found by position: Features, AI Settings, Sync, About.
  private static let tabCount = 4
  private static let tabLabels: [CoverageExemption] = [.label("Features"), .label("AI Settings"), .label("Sync"), .label("About Memoir")]

  @MainActor
  func testShouldOpenEveryTabOfTheSettingsWindow() throws {
    try Flow(
      id: "memoir.settings.window-tabs", title: "The Settings window opens every tab", app: "Memoir", tags: ["settings"],
      launch: UITestLaunch(scenario: "money-history"), devices: [.mac], coverageExemptions: Self.tabLabels,
      steps: [
        Step("Open Settings", expected: "The window has Features, AI, Sync and About tabs, and stays open on each.", audit: .skip) { context in
          context.app.typeKey(",", modifierFlags: .command)
          try context.waitUntil("the Settings window's \(Self.tabCount) tabs") { Self.tabs(context).count == Self.tabCount }
        } assertions: { context in
          for (index, tab) in Self.tabs(context).enumerated() {
            tab.tapOrClick()
            XCTAssertEqual(Self.tabs(context).count, Self.tabCount, "the Settings window stays open after opening tab \(index + 1)")
          }
        }
      ]
    ).run(in: self)
  }

  @MainActor
  private static func tabs(_ context: FlowContext) -> [XCUIElement] {
    context.app.windows.matching(identifier: FlowContext.macSettingsWindow).firstMatch.toolbars.buttons.allElementsBoundByIndex
  }
}
