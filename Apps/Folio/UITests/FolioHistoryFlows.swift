import ShadowUITesting
import XCTest

nonisolated final class FolioHistoryFlows: XCTestCase {
  @MainActor
  func testShouldKeepAVersionAndGoBackToOne() throws {
    let trip = Seeded.page("trip-plan")
    let named = FolioRow.version(Seeded.version("trip-plan.named"))
    try Flow(
      id: "folio.history.restore", title: "A page keeps a version under a name and goes back to an older one", app: FolioFlows.app, tags: ["history"],
      launch: FolioFlows.workspace, coverageExemptions: .folio,
      steps: [
        Step("Change the page", expected: "The words are added to the line.") { context in
          try context.waitForLaunch()
          try context.openPage(trip, titled: "Trip Plan")
          let friday = Seeded.block("trip-plan", "day-1")
          try context.reveal(FolioRow.text(friday))
          context.placeCaret(atEndOf: context.element(FolioRow.text(friday)))
          context.write(" and unpack")
        } assertions: { context in
          try context.requireText("Friday: arrive before lunch and unpack", because: "typing goes on at the end of the line")
        },
        Step("Keep it as a version", expected: "It is in the list under its name.") { context in
          try context.choosePageOption(LibraryAccessibilityID.menuHistory, titled: "Version History…")
          try context.waitFor(named)
          try context.tap(HistoryAccessibilityID.save)
          try context.answerAlert(HistoryAccessibilityID.nameField, "Before the trip", confirm: HistoryAccessibilityID.nameConfirm)
        } assertions: { context in
          try context.waitUntil("the new version in the list") { context.row(withPrefix: FolioRow.versions, naming: "Before the trip").exists }
          try context.requirePresent(named, because: "the older versions stay")
        },
        // The message with Undo goes by itself after a while, so the step takes it before it is captured and audited.
        Step("Go back to an older one, and take that back", expected: "The page has its old text, and Undo brings the new one again.") { context in
          try context.tap(named)
          try context.pressEnabled(HistoryAccessibilityID.restore)
          try context.tap(HistoryAccessibilityID.restoreConfirm)
          try context.waitForAbsence(HistoryAccessibilityID.restoreConfirm)
          try context.requireText("Sunday: rent a boat", because: "the older version had a boat")
          try context.tap(HistoryAccessibilityID.undoRestore)
        } assertions: { context in
          try context.requireText("Friday: arrive before lunch and unpack", because: "the page as it was before was kept")
          try context.requireNoText("Sunday: rent a boat", because: "the boat went with the older version")
        },
      ]
    ).run(in: self)
  }

  @MainActor
  func testShouldSettleAConflict() throws {
    let milk = Seeded.block("shopping-list", "milk")
    let conflict = Seeded.conflict("shopping-list.milk")
    try Flow(
      id: "folio.history.conflict", title: "A text two devices changed is settled either way", app: FolioFlows.app, tags: ["history"], launch: FolioFlows.workspace,
      coverageExemptions: .folio,
      steps: [
        Step("Open the page", expected: "It shows one of the texts and says that there is another.") { context in
          try context.waitForLaunch()
          try context.openPage(Seeded.page("shopping-list"), titled: "Shopping List")
        } assertions: { context in
          try context.requirePresent(HistoryAccessibilityID.bannerReview, because: "the owner has to choose")
          try context.requireValue(FolioRow.text(milk), "Oat milk, two cartons", because: "nothing is changed before the owner chose")
        },
        Step("Use the other text, and take that back", expected: "The page has the other text at once, and Undo brings the choice back.") { context in
          try context.tap(HistoryAccessibilityID.bannerReview)
          try context.press(FolioRow.useOther(conflict))
          try context.requireValue(FolioRow.text(milk), "Oat milk and a bag of flour", because: "the owner chose it")
          try context.requireAbsent(HistoryAccessibilityID.bannerReview, because: "nothing is left to choose")
          try context.tap(HistoryAccessibilityID.conflictsUndo)
        } assertions: { context in
          try context.requireValue(FolioRow.text(milk), "Oat milk, two cartons", because: "Undo brings the text back")
          try context.requirePresent(HistoryAccessibilityID.bannerReview, because: "there is a choice to make again")
        },
        Step("Keep the text on the page", expected: "The page stays as it is and has no conflict anymore.") { context in
          try context.tap(HistoryAccessibilityID.bannerReview)
          try context.press(FolioRow.keepCurrent(conflict))
          try context.waitForAbsence(FolioRow.keepCurrent(conflict))
        } assertions: { context in
          try context.requireAbsent(HistoryAccessibilityID.bannerReview, because: "the choice is made")
          try context.requireValue(FolioRow.text(milk), "Oat milk, two cartons", because: "the owner kept it")
        },
      ]
    ).run(in: self)
  }
}

extension FlowContext {
  /// SwiftUI hands an alert's field to the system, which may leave its identifier behind; then it is the only field of the alert.
  fileprivate func answerAlert(_ field: String, _ answer: String, confirm: String, file: StaticString = #filePath, line: UInt = #line) throws {
    let named = element(field)
    let target = named.waitForExistence(timeout: 5) ? named : device.choose(phone: app.alerts, mac: app.sheets).textFields.firstMatch
    guard target.waitForExistence(timeout: 5) else { throw FlowExpectationFailure("No field asks for a name", file: file, line: line) }
    target.tapOrClick()
    target.typeText(answer)
    try pressEnabled(confirm, file: file, line: line)
    try waitForAbsence(confirm, file: file, line: line)
  }
}
