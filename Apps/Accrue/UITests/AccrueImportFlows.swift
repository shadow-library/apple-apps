import ShadowUITesting
import XCTest

nonisolated final class AccrueImportFlows: XCTestCase {
  @MainActor
  func testShouldImportExpensesFromAFile() throws {
    try Flow(
      id: "accrue.import.file", title: "Expenses come in from a file, can be undone, and are not added twice", app: "Accrue", tags: ["import", "money"],
      launch: AccrueLaunch.everythingDefault, coverageExemptions: .menuButtons,
      steps: [
        Step("Open Import Expenses from Settings", expected: "The instructions can be copied and a file chosen.") { context in
          try context.open(.settings)
          try context.press(DataAccessibilityID.settingsImport)
          try context.press(ImportAccessibilityID.guideCopy)
        } assertions: { context in
          try context.requirePresent(ImportAccessibilityID.guideShare, because: "the instructions can be shared too")
          try context.reveal(ImportAccessibilityID.fileChoose)
        },
        Step("Choose the file", expected: "It shows the euro and franc totals, the budget francs need, and the expense it cannot read.") { context in
          try context.press(ImportAccessibilityID.fileChoose)
          try context.waitFor(ImportAccessibilityID.reviewImport)
        } assertions: { context in
          try context.expectLabel(ImportAccessibilityID.reviewTotal("EUR"), contains: ["2 expenses", "€48.98"])
          try context.expectLabel(ImportAccessibilityID.reviewTotal("CHF"), contains: ["1 expense", "CHF 18.90"])
          try context.requireValue(ImportAccessibilityID.reviewBudget("CHF"), "1", because: "a missing budget is suggested")
          try context.expectLabel(ImportAccessibilityID.reviewProblems, contains: ["1 expense"])
        },
        Step("Leave the franc budget out", expected: "Its expense is left out too, and can be taken back in.") { context in
          try context.flip(ImportAccessibilityID.reviewBudget("CHF"))
          try context.reveal(ImportAccessibilityID.reviewWithoutBudget)
          try context.requireAbsent(ImportAccessibilityID.reviewTotal("CHF"), because: "no budget counts francs")
          try context.flip(ImportAccessibilityID.reviewBudget("CHF"))
        } assertions: { context in
          try context.requireAbsent(ImportAccessibilityID.reviewWithoutBudget, because: "the budget is started again")
        },
        Step("Import, then undo", expected: "Three expenses come in and go again.") { context in
          try context.press(ImportAccessibilityID.reviewImport)
          try context.expectLabel(ImportAccessibilityID.doneSummary, contains: ["3 expenses imported", "1 budget added"])
          try context.press(ImportAccessibilityID.doneUndo)
          try context.tap(ImportAccessibilityID.doneUndoConfirm)
        } assertions: { context in
          try context.waitFor(ImportAccessibilityID.doneUndone)
        },
        Step("Import the same file again", expected: "The deleted expenses are offered back and come in.") { context in
          try context.press(ImportAccessibilityID.doneAnotherFile)
          try context.press(ImportAccessibilityID.fileChoose)
          try context.requireValue(ImportAccessibilityID.reviewDeleted, "1", because: "the file brings nothing else")
          try context.press(ImportAccessibilityID.reviewImport)
          try context.waitFor(ImportAccessibilityID.doneSummary)
          try context.press(ImportAccessibilityID.doneViewExpenses)
          try context.waitFor(AccrueScreen.expenses.anchor)
        } assertions: { context in
          _ = try context.row(named: "Imported Kiosk", prefix: MoneyRowPrefix.expense)
        },
        Step("Choose the file once more from Expenses", expected: "Everything in it is already here, so there is nothing to import.") { context in
          try context.open(.expenses)
          try context.tap(MoneyAccessibilityID.expensesMenu)
          try context.tap(MoneyAccessibilityID.expensesMenuImport)
          try context.press(ImportAccessibilityID.fileChoose)
        } assertions: { context in
          try context.waitFor(ImportAccessibilityID.reviewNothing)
          try context.expectLabel(ImportAccessibilityID.reviewAlreadyImported, contains: ["3 expenses"])
          try context.expectDisabled(ImportAccessibilityID.reviewImport)
        },
      ]
    ).run(in: self)
  }
}
