import ShadowUITesting
import XCTest

nonisolated final class MemoirQuestsFlows: XCTestCase {
  private static let everything = UITestLaunch(scenario: "everything-default")

  private static var questLibrary: Flow {
    Flow(
      id: "memoir.quests.library", title: "Quest list, search and detail", app: "Memoir", tags: ["quests"], launch: everything,
      steps: [
        Step("Open the quests", expected: "The list shows its search field without a pull-down.") { context in
          try context.openDestination(tab: "plan", destination: "quests")
          try context.waitFor(QuestsAccessibilityID.listFilter)
        } assertions: { context in
          XCTAssertTrue(context.app.searchFields.firstMatch.waitForExistence(timeout: FlowContext.defaultTimeout), "the search field is on screen before any pull-down")
        },
        Step("Open a quest", expected: "The detail shows the streak tiles in full and today's status.") { context in
          let row = context.app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH %@", QuestsAccessibilityID.listRow(""))).firstMatch
          XCTAssertTrue(row.waitForExistence(timeout: FlowContext.defaultTimeout), "a quest is listed")
          row.tap()
          try context.waitFor(QuestsAccessibilityID.detailStat)
        } assertions: { context in
          try context.requirePresent(QuestsAccessibilityID.detailEdit, because: "an active quest can be edited")
        },
      ])
  }

  private static var builderCancel: Flow {
    Flow(
      id: "memoir.quests.builder-cancel", title: "Quest builder name limit and cancel", app: "Memoir", tags: ["quests"], launch: everything,
      coverageExemptions: [.descendants(of: .datePicker)],
      steps: [
        Step("Open the builder", expected: "A new quest's builder opens.", audit: .skip) { context in
          try context.openDestination(tab: "plan", destination: "quests")
          try context.tap(QuestsAccessibilityID.listNewQuest)
          try context.waitFor(QuestsAccessibilityID.builderName)
        },
        Step("Paste a name past the limit", expected: "The name is cut to 120 characters and the counter says so.", audit: .skip) { context in
          try context.type(String(repeating: "q", count: 130), into: QuestsAccessibilityID.builderName)
          context.dismissKeyboard()
        } assertions: { context in
          let field = context.element(QuestsAccessibilityID.builderName)
          XCTAssertEqual((field.value as? String)?.count, 120, "the name stops at the limit")
          try context.requirePresent(QuestsAccessibilityID.builderNameCount, because: "the counter shows near the limit")
        },
        Step("Cancel with unsaved edits", expected: "Cancel asks whether to discard the edits.", audit: .skip) { context in
          try context.tap(QuestsAccessibilityID.builderCancel)
          try context.waitFor(QuestsAccessibilityID.builderDiscard)
        },
        Step("Keep editing", expected: "The question closes and the builder stays open.", audit: .skip) { context in
          switch context.device.kind {
          case .phone, .pad: context.app.otherElements["PopoverDismissRegion"].tap()
          case .mac: try context.tap(QuestsAccessibilityID.builderKeepEditing)
          }
          try context.waitForAbsence(QuestsAccessibilityID.builderDiscard)
        } assertions: { context in
          try context.requirePresent(QuestsAccessibilityID.builderName, because: "the owner stayed in the builder")
        },
        Step("Discard", expected: "Cancel asks again and Discard returns to the list.", audit: .skip) { context in
          try context.tap(QuestsAccessibilityID.builderCancel)
          try context.tap(QuestsAccessibilityID.builderDiscard)
          try context.waitFor(QuestsAccessibilityID.listFilter)
        },
        Step("Cancel without edits", expected: "Cancel leaves the builder at once.", audit: .skip) { context in
          try context.tap(QuestsAccessibilityID.listNewQuest)
          try context.waitFor(QuestsAccessibilityID.builderName)
          try context.tap(QuestsAccessibilityID.builderCancel)
          try context.waitFor(QuestsAccessibilityID.listFilter)
        },
      ])
  }

  private static var questCrud: Flow {
    let memo = QuestMemo()
    return Flow(
      id: "memoir.quests.crud", title: "A quest is created, renamed, duplicated and deleted", app: "Memoir", tags: ["quests", "daily-loop"], launch: everything,
      coverageExemptions: [.descendants(of: .datePicker)],
      steps: [
        Step("Create a quest", expected: "The new quest is listed beside the one that was there.", audit: .skip) { context in
          try context.openDestination(tab: "plan", destination: "quests")
          try context.waitFor(QuestsAccessibilityID.listFilter)
          try context.waitUntil("the first quest to be listed") { context.identifiers(withPrefix: QuestsAccessibilityID.listRow("")).count == 1 }
          memo.known = Set(context.identifiers(withPrefix: QuestsAccessibilityID.listRow("")).map(\.identifier))
          try context.tap(QuestsAccessibilityID.listNewQuest)
          try context.enter(memo.name, into: QuestsAccessibilityID.builderName)
          context.dismissKeyboard()
          try context.waitUntil("Create to be available") { context.isEnabled(QuestsAccessibilityID.builderSave) }
          try context.tap(QuestsAccessibilityID.builderSave)
          try context.waitFor(QuestsAccessibilityID.listFilter)
        } assertions: { context in
          try context.waitUntil("two quests to be listed") { context.identifiers(withPrefix: QuestsAccessibilityID.listRow("")).count == 2 }
          memo.row = try XCTUnwrap(Set(context.identifiers(withPrefix: QuestsAccessibilityID.listRow("")).map(\.identifier)).subtracting(memo.known).first)
          try context.requireLabel(of: memo.row, containing: memo.name, because: "the row names the quest")
        },
        Step("Rename it", expected: "The quest's detail shows the new name.", audit: .skip) { context in
          try context.tap(memo.row)
          try context.press(QuestsAccessibilityID.detailEdit)
          try context.enter(memo.renamed, into: QuestsAccessibilityID.builderName, replacing: true)
          context.dismissKeyboard()
          try context.waitUntil("Save to be available") { context.isEnabled(QuestsAccessibilityID.builderSave) }
          try context.tap(QuestsAccessibilityID.builderSave)
          try context.waitFor(QuestsAccessibilityID.detailEdit)
        } assertions: { context in
          try context.waitUntil("the new name in the title") { context.app.navigationBars[memo.renamed].exists }
        },
        Step("Duplicate it", expected: "A third quest is listed.", audit: .skip) { context in
          try context.press(QuestsAccessibilityID.detailDuplicate)
          try context.waitFor(QuestsAccessibilityID.builderName)
          context.dismissKeyboard()
          try context.waitUntil("Create to be available") { context.isEnabled(QuestsAccessibilityID.builderSave) }
          try context.tap(QuestsAccessibilityID.builderSave)
          try context.waitForAbsence(QuestsAccessibilityID.builderName)
          try Self.backToList(context)
        } assertions: { context in
          try context.waitUntil("three quests to be listed") { context.identifiers(withPrefix: QuestsAccessibilityID.listRow("")).count == 3 }
        },
        Step("Delete the renamed one", expected: "It leaves the active list and is kept as history.", audit: .skip) { context in
          try context.tap(memo.row)
          try context.press(QuestsAccessibilityID.detailDelete)
          try context.tap(QuestsAccessibilityID.detailDeleteDialogConfirm)
          try context.waitForAbsence(QuestsAccessibilityID.detailDeleteDialogConfirm)
          try Self.backToList(context)
        } assertions: { context in
          try context.waitUntil("two active quests") { context.identifiers(withPrefix: QuestsAccessibilityID.listRow("")).count == 2 }
          try context.requireAbsent(memo.row, because: "a deleted quest is no longer active")
        },
      ])
  }

  @MainActor
  private static func backToList(_ context: FlowContext) throws {
    if context.device.kind == .mac {
      try context.tap(NavigationAccessibilityID.sidebarRow("quests"))
    } else {
      var attempts = 0
      while !context.exists(QuestsAccessibilityID.listFilter), attempts < 4 {
        try context.goBack()
        attempts += 1
      }
    }
    try context.waitFor(QuestsAccessibilityID.listFilter)
  }

  @MainActor func testShouldCreateRenameDuplicateAndDeleteAQuest() throws { try Self.questCrud.run(in: self) }
  @MainActor func testShouldShowTheQuestSearchAndDetail() throws { try Self.questLibrary.run(in: self) }
  @MainActor func testShouldLimitTheNameAndCancelTheBuilder() throws { try Self.builderCancel.run(in: self) }
}

@MainActor
private final class QuestMemo {
  let name = "Stretch ten minutes"
  let renamed = "Stretch twenty minutes"
  var known = Set<String>()
  var row = ""
}
