import ShadowCore
import ShadowUITesting
import XCTest

nonisolated final class MemoirJournalFlows: XCTestCase {
  private static let everything = UITestLaunch(scenario: "everything-default")
  private static let text = "Walked to the river"

  @MainActor
  func testShouldGuardUnsavedJournalText() throws {
    try Flow(
      id: "memoir.journal.unsaved-text", title: "Journal asks before it drops typed text", app: "Memoir", tags: ["journal"], launch: Self.everything,
      steps: [
        Step("Type an entry", expected: "The editor holds the text and Back is replaced by Cancel.", coverageExemptions: [.label("Hide Sidebar"), .label("Show Sidebar")]) {
          context in
          try context.openLogEntry("journal")
          try context.type(Self.text, into: LogAccessibilityID.journalEditor)
          try context.waitFor(LogAccessibilityID.journalCancel)
          try Self.dismissKeyboard(context)
        } assertions: { context in
          try Self.requireText(context)
          if context.device.kind == .phone {
            XCTAssertFalse(context.app.navigationBars.buttons.matching(identifier: "BackButton").firstMatch.exists, "the back button is replaced while text is unsaved")
          }
        },
        Step("Try to leave", expected: "The edge swipe does not leave; Cancel (phone) or another sidebar row (Mac) asks whether to discard the entry.") { context in
          switch context.device.kind {
          case .phone:
            let edge = context.app.coordinate(withNormalizedOffset: CGVector(dx: 0, dy: 0.5))
            edge.press(forDuration: 0.1, thenDragTo: context.app.coordinate(withNormalizedOffset: CGVector(dx: 0.8, dy: 0.5)))
            try context.requirePresent(LogAccessibilityID.journalEditor, because: "the edge swipe did not leave the journal")
            try context.tap(LogAccessibilityID.journalCancel)
          case .pad, .mac:
            try context.tap(NavigationAccessibilityID.sidebarRow("settings"))
          }
          try context.waitFor(LogAccessibilityID.journalDiscard)
        } assertions: { context in
          try context.requirePresent(LogAccessibilityID.journalDiscard, because: "the confirmation offers Discard")
        },
        Step("Keep editing", expected: "The confirmation closes and the text is kept.") { context in
          switch context.device.kind {
          case .phone, .pad: context.app.otherElements["PopoverDismissRegion"].tap()
          case .mac: try context.tap(LogAccessibilityID.journalKeepEditing)
          }
          try context.waitForAbsence(LogAccessibilityID.journalDiscard)
        } assertions: { context in
          try context.requirePresent(LogAccessibilityID.journalEditor, because: "the owner stayed in the journal")
          try Self.requireText(context)
        },
        Step("Cancel and discard", expected: "Cancel asks again; Discard drops the text and leaves the journal on the phone or empties it on the Mac.") { context in
          try context.tap(LogAccessibilityID.journalCancel)
          try context.tap(LogAccessibilityID.journalDiscard)
        } assertions: { context in
          switch context.device.kind {
          case .phone: try context.requireAbsent(LogAccessibilityID.journalEditor, because: "Cancel left the journal")
          case .pad, .mac: try context.requireAbsent(LogAccessibilityID.journalCancel, because: "the text is gone")
          }
        },
        Step("Open the journal again", expected: "The editor is empty.") { context in
          try context.tap(context.device.choose(phone: NavigationAccessibilityID.logHubRow("journal"), mac: NavigationAccessibilityID.sidebarRow("journal")))
          try context.waitFor(LogAccessibilityID.journalEditor)
        } assertions: { context in
          XCTAssertEqual(context.element(LogAccessibilityID.journalEditor).value as? String ?? "", "", "the discarded text did not come back")
          try context.requireAbsent(LogAccessibilityID.journalCancel, because: "nothing is unsaved")
        },
      ]
    ).run(in: self)
  }

  @MainActor
  func testShouldLetBackLeaveWhenNothingIsTyped() throws {
    try Flow(
      id: "memoir.journal.no-text", title: "Journal leaves without asking when nothing is typed", app: "Memoir", tags: ["journal"], launch: Self.everything, devices: [.phone],
      steps: [
        Step("Type spaces only", expected: "Whitespace is not unsaved work, so Back stays.") { context in
          try context.openLogEntry("journal")
          try context.type("   ", into: LogAccessibilityID.journalEditor)
          try Self.dismissKeyboard(context)
        } assertions: { context in
          try context.requireAbsent(LogAccessibilityID.journalCancel, because: "whitespace alone is not unsaved work")
        },
        Step("Go back", expected: "The journal closes without a confirmation.") { context in
          try context.goBack()
        } assertions: { context in
          try context.requireAbsent(LogAccessibilityID.journalEditor, because: "the owner left")
          try context.requireAbsent(LogAccessibilityID.journalDiscard, because: "no confirmation appeared")
        },
      ]
    ).run(in: self)
  }

  @MainActor
  func testShouldShowTheMoodButtonsWithoutBreakingWords() throws {
    for appearance in [UITestLaunchOptions.Appearance.light, .dark] {
      try Flow(
        id: "memoir.journal.mood-\(appearance.rawValue)", title: "Journal mood buttons keep their words whole (\(appearance.rawValue))", app: "Memoir", tags: ["journal"],
        launch: UITestLaunch(scenario: "everything-default", appearance: appearance),
        steps: [
          Step(
            "Open the journal", expected: "The editor sits on the field well and the five moods share one row, every label whole.",
            coverageExemptions: [.label("Hide Sidebar"), .label("Show Sidebar")]
          ) { context in
            try context.openLogEntry("journal")
            try context.waitFor(LogAccessibilityID.journalEditor)
          } assertions: { context in
            let buttons = (1...5).map { context.element(LogAccessibilityID.journalMood(String($0))) }
            let window = context.app.windows.firstMatch.frame
            for (index, button) in buttons.enumerated() {
              XCTAssertTrue(button.exists, "mood \(index + 1) is on screen")
              XCTAssertGreaterThanOrEqual(button.frame.minX, window.minX, "mood \(index + 1) starts inside the window")
              XCTAssertLessThanOrEqual(button.frame.maxX, window.maxX, "mood \(index + 1) ends inside the window")
            }
            XCTAssertEqual(Set(buttons.map { $0.frame.minY.rounded() }).count, 1, "the five moods share one row at the default text size")
          }
        ]
      ).run(in: self)
    }
  }

  @MainActor
  private static func dismissKeyboard(_ context: FlowContext) throws {
    let start = context.element(LogAccessibilityID.journalMood("3")).coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
    start.press(forDuration: 0.05, thenDragTo: context.app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.12)))
    try context.waitUntil("the keyboard to hide") { !context.app.keyboards.firstMatch.exists }
  }

  @MainActor
  private static func requireText(_ context: FlowContext) throws {
    try context.waitUntil("the editor to hold the typed text") { (context.element(LogAccessibilityID.journalEditor).value as? String)?.contains(text) == true }
  }
}
