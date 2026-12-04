import ShadowUITesting
import XCTest

nonisolated final class MemoirLogFlows: XCTestCase {
  private static let everything = UITestLaunch(scenario: "everything-default")

  @MainActor
  func testShouldSaveAJournalEntryWithAMood() throws {
    let text = "Cleared the inbox before lunch"
    try Flow(
      id: "memoir.log.journal-save", title: "A journal entry saves with its mood and is listed", app: "Memoir", tags: ["log", "journal"], launch: Self.everything,
      coverageExemptions: [.label("Hide Sidebar"), .label("Show Sidebar")],
      steps: [
        Step("Write an entry and pick a mood", expected: "Save becomes available and Back gives way to Cancel while text is unsaved.", audit: .skip) { context in
          try context.openLogEntry("journal")
          try context.requireAbsent(LogAccessibilityID.journalCancel, because: "nothing is typed")
          try context.type(text, into: LogAccessibilityID.journalEditor)
          try context.press(LogAccessibilityID.journalMood("4"))
        } assertions: { context in
          try context.requirePresent(LogAccessibilityID.journalCancel, because: "the entry holds unsaved text")
          XCTAssertTrue(context.element(LogAccessibilityID.journalSave).isEnabled, "an entry with text can be saved")
        },
        Step("Save the entry", expected: "The entry is confirmed, listed once, and the editor is empty.", audit: .skip) { context in
          try context.press(LogAccessibilityID.journalSave)
          try context.waitFor(LogAccessibilityID.journalSaveConfirmation)
        } assertions: { context in
          try context.requireAbsent(LogAccessibilityID.journalSaveFailure, because: "the entry saved")
          try context.requireAbsent(LogAccessibilityID.journalCancel, because: "nothing is unsaved after a save")
          try context.requirePresent(LogAccessibilityID.journalEditor, because: "the journal stays open")
          XCTAssertEqual(context.element(LogAccessibilityID.journalEditor).value as? String ?? "", "", "the saved text left the editor")
          try context.waitUntil("the saved entry to be listed") { context.identifiers(withPrefix: LogAccessibilityID.journalEntry("")).count == 1 }
          try context.requireAbsent(LogAccessibilityID.journalEmpty, because: "an entry exists")
        },
        Step("Open the journal again", expected: "The saved entry is still listed after leaving and coming back.", audit: .skip) { context in
          if context.device.kind == .mac {
            try context.tap(NavigationAccessibilityID.sidebarRow("settings"))
            try context.tap(NavigationAccessibilityID.sidebarRow("journal"))
          } else {
            try context.goBack()
            try context.tap(NavigationAccessibilityID.logHubRow("journal"))
          }
          try context.waitFor(LogAccessibilityID.journalEditor)
        } assertions: { context in
          try context.waitUntil("the saved entry to be listed") { context.identifiers(withPrefix: LogAccessibilityID.journalEntry("")).count == 1 }
          try context.requireLabel(of: try context.firstIdentifier(withPrefix: LogAccessibilityID.journalEntry("")), containing: text, because: "the list shows the text")
        },
      ]
    ).run(in: self)
  }

  @MainActor
  func testShouldSaveAMealWithItsCalories() throws {
    try Flow(
      id: "memoir.log.meal-save", title: "A meal needs a name and is listed with its calories once saved", app: "Memoir", tags: ["log", "meals"], launch: Self.everything,
      steps: [
        Step("Open the meal sheet", expected: "Nothing is logged yet and the sheet offers a name and calories.", audit: .skip) { context in
          try context.openLogEntry("meals")
          try context.requirePresent(LogAccessibilityID.mealsEmpty, because: "no meal is logged today")
          try context.press(LogAccessibilityID.mealsAdd)
          try context.waitFor(LogAccessibilityID.mealEntryName)
        },
        Step("Leave the name empty", expected: "Save stays unavailable until the meal has a name.", audit: .skip) { context in
          try context.waitFor(LogAccessibilityID.mealEntrySave)
        } assertions: { context in
          XCTAssertFalse(context.element(LogAccessibilityID.mealEntrySave).isEnabled, "a meal needs a name")
        },
        Step("Name it and enter the calories", expected: "Save becomes available and the sheet closes on saving, listing the meal with its calories.", audit: .skip) { context in
          try context.type("Lentil soup", into: LogAccessibilityID.mealEntryName)
          try context.enter("420", into: LogAccessibilityID.mealEntryCalories, replacing: true)
          XCTAssertTrue(context.element(LogAccessibilityID.mealEntrySave).isEnabled, "a named meal with calories can be saved")
          try context.confirmSheet(LogAccessibilityID.mealEntrySave)
          try context.waitForAbsence(LogAccessibilityID.mealEntryName)
        } assertions: { context in
          try context.waitUntil("the meal to be listed") { context.identifiers(withPrefix: LogAccessibilityID.meal("")).count == 1 }
          try context.requireAbsent(LogAccessibilityID.mealsEmpty, because: "a meal is logged")
          try context.requireLabel(of: try context.firstIdentifier(withPrefix: LogAccessibilityID.meal("")), containing: "420", because: "the row shows its calories")
          try context.requireAbsent(LogAccessibilityID.mealsSaveFailure, because: "the meal saved")
        },
      ]
    ).run(in: self)
  }

  @MainActor
  func testShouldSaveAWeightAndAskBeforeReplacingIt() throws {
    try Flow(
      id: "memoir.log.weight-save", title: "A weight saves once a day and asks before it is replaced", app: "Memoir", tags: ["log", "weight"], launch: Self.everything,
      steps: [
        Step("Save a weight", expected: "Today's weight shows what was saved and the entry is listed.", audit: .skip) { context in
          try context.openLogEntry("weight")
          try context.enter("72.4", into: LogAccessibilityID.weightInput)
          try context.press(LogAccessibilityID.weightSave)
          try context.waitFor(LogAccessibilityID.weightSaveConfirmation)
        } assertions: { context in
          try context.requireLabel(of: LogAccessibilityID.weightToday, containing: "72.4", because: "today's weight is the saved one")
          try context.waitUntil("the entry to be listed") { context.hasIdentifier(withPrefix: LogAccessibilityID.weightEntry("")) }
          try context.requireAbsent(LogAccessibilityID.weightSaveFailure, because: "the weight saved")
        },
        Step("Save another weight and keep the first", expected: "Replacing asks first, and Cancel leaves today's weight as it was.", audit: .skip) { context in
          try context.enter("71.9", into: LogAccessibilityID.weightInput, replacing: true)
          try context.press(LogAccessibilityID.weightSave)
          try context.waitFor(LogAccessibilityID.weightReplace)
          if context.device.kind == .mac {
            try context.tap(LogAccessibilityID.weightReplaceCancel)
          } else {
            context.app.otherElements["PopoverDismissRegion"].tap()
          }
          try context.waitForAbsence(LogAccessibilityID.weightReplace)
        } assertions: { context in
          try context.requireLabel(of: LogAccessibilityID.weightToday, containing: "72.4", because: "cancelling replaced nothing")
        },
        Step("Replace it", expected: "Confirming replaces today's weight with the new one.", audit: .skip) { context in
          try context.press(LogAccessibilityID.weightSave)
          try context.waitFor(LogAccessibilityID.weightReplace)
          try context.tap(LogAccessibilityID.weightReplace)
          try context.waitForAbsence(LogAccessibilityID.weightReplace)
        } assertions: { context in
          try context.requireLabel(of: LogAccessibilityID.weightToday, containing: "71.9", because: "today's weight was replaced")
          try context.waitUntil("one entry for today") { context.identifiers(withPrefix: LogAccessibilityID.weightEntry("")).count == 1 }
        },
      ]
    ).run(in: self)
  }

  @MainActor
  func testShouldCreateAMetricAndLogAValueForIt() throws {
    let known = Memo()
    try Flow(
      id: "memoir.log.metric-save", title: "A custom metric is created and a value is logged for it", app: "Memoir", tags: ["log", "body"], launch: Self.everything,
      steps: [
        Step("Open the new metric sheet", expected: "The sheet asks for a name and a unit.", audit: .skip) { context in
          try context.openLogEntry("bodyAndHealth")
          known.ids = Set(context.identifiers(withPrefix: LogAccessibilityID.bodyEntry("")).map(\.identifier))
          try context.tap(LogAccessibilityID.bodyNewMetric)
          try context.waitFor(LogAccessibilityID.metricFormName)
        },
        Step("Name it and save", expected: "The sheet closes and the metric is on the screen with an empty entry field.", audit: .skip) { context in
          try context.type("Glucose", into: LogAccessibilityID.metricFormName)
          try context.type("mmol/L", into: LogAccessibilityID.metricFormUnit)
          try context.confirmSheet(LogAccessibilityID.metricFormSave)
          try context.waitForAbsence(LogAccessibilityID.metricFormName)
        } assertions: { context in
          try context.waitUntil("the new metric's entry field") {
            !Set(context.identifiers(withPrefix: LogAccessibilityID.bodyEntry("")).map(\.identifier)).subtracting(known.ids).isEmpty
          }
        },
        Step("Log a value", expected: "The value is confirmed and shown as today's.", audit: .skip) { context in
          let entry = try XCTUnwrap(Set(context.identifiers(withPrefix: LogAccessibilityID.bodyEntry("")).map(\.identifier)).subtracting(known.ids).first)
          let key = String(entry.dropFirst(LogAccessibilityID.bodyEntry("").count))
          known.key = key
          try context.enter("5.4", into: entry)
          try context.press(LogAccessibilityID.bodySave(key))
          try context.waitFor(LogAccessibilityID.bodySaveConfirmation)
        } assertions: { context in
          try context.requireLabel(of: LogAccessibilityID.bodyValue(known.key), containing: "5.4", because: "today's value is the one logged")
          try context.requireAbsent(LogAccessibilityID.bodySaveFailure, because: "the value saved")
        },
      ]
    ).run(in: self)
  }

  @MainActor
  func testShouldLogASideQuest() throws {
    try Flow(
      id: "memoir.log.side-quest-save", title: "A side quest is logged and listed", app: "Memoir", tags: ["log", "side-quests"], launch: Self.everything,
      steps: [
        Step("Open the side quests", expected: "Nothing is logged yet and Log it is unavailable without a name.", audit: .skip) { context in
          try context.openLogEntry("sideQuests")
          try context.waitFor(LogAccessibilityID.sideQuestsName)
        } assertions: { context in
          try context.requirePresent(LogAccessibilityID.sideQuestsEmpty, because: "nothing is logged yet")
          XCTAssertFalse(context.element(LogAccessibilityID.sideQuestsSave).isEnabled, "a side quest needs a name")
        },
        Step("Name one and log it", expected: "The side quest is confirmed and listed.", audit: .skip) { context in
          try context.enter("Fixed the bike light", into: LogAccessibilityID.sideQuestsName)
          try context.press(LogAccessibilityID.sideQuestsSave)
          try context.waitFor(LogAccessibilityID.sideQuestsSaveConfirmation)
        } assertions: { context in
          try context.waitUntil("the side quest to be listed") { context.identifiers(withPrefix: LogAccessibilityID.sideQuest("")).count == 1 }
          try context.requireAbsent(LogAccessibilityID.sideQuestsEmpty, because: "a side quest is logged")
          try context.requireLabel(of: try context.firstIdentifier(withPrefix: LogAccessibilityID.sideQuest("")), containing: "Fixed the bike light", because: "the row names it")
          try context.requireAbsent(LogAccessibilityID.sideQuestsSaveFailure, because: "the side quest saved")
        },
      ]
    ).run(in: self)
  }
}

@MainActor
private final class Memo {
  var ids = Set<String>()
  var key = ""
}
