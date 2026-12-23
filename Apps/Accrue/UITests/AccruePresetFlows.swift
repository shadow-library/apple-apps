import Foundation
import ShadowUITesting
import XCTest

nonisolated final class AccruePresetFlows: XCTestCase {
  @MainActor private static var coffee: UUID { ScenarioRecord.id(.preset, "everything-default", "coffee") }
  @MainActor private static var shawarma: UUID { ScenarioRecord.id(.preset, "everything-default", "shawarma") }

  @MainActor
  func testShouldSaveAnExpenseAsAPreset() throws {
    let expense = Captured()
    try Flow(
      id: "accrue.presets.save-from-expense", title: "An expense saved as a preset is listed in Presets", app: "Accrue", tags: ["money", "presets"],
      launch: AccrueLaunch.everythingDefault, coverageExemptions: .menuButtons,
      steps: [
        Step("Add an expense", expected: "The expense is on the list.") { context in
          try context.addExpense(amount: "12.50", note: "Falafel")
        } assertions: { context in
          expense.text = try context.expenseRow(named: "Falafel").uuidString
        },
        Step("Save it as a preset from its detail", expected: "The preset form opens with the expense's note and amount.") { context in
          try context.press(MoneyAccessibilityID.expenseRow(try expense.id()))
          try context.tap(MoneyAccessibilityID.expenseMore)
          try context.tap(MoneyAccessibilityID.expenseSaveAsPreset)
        } assertions: { context in
          try context.waitFor(MoneyAccessibilityID.presetFormName)
          try context.requireValue(MoneyAccessibilityID.presetFormName, "Falafel", because: "the preset starts from the expense's note")
        },
        Step("Save the preset", expected: "The form closes.") { context in
          try context.tap(MoneyAccessibilityID.presetFormSave)
          try context.waitForAbsence(MoneyAccessibilityID.presetFormSave)
        } assertions: { _ in
        },
        Step("Open Presets", expected: "The new preset is listed with its price, after the two seeded ones.") { context in
          try context.open(.presets)
        } assertions: { context in
          let falafel = try context.row(named: "Falafel", prefix: MoneyRowPrefix.preset)
          try context.expectLabel(MoneyAccessibilityID.presetRow(falafel), contains: ["Falafel", "€12.50"])
        },
      ]
    ).run(in: self)
  }

  @MainActor
  func testShouldLogAPresetInOneTapAndUndoIt() throws {
    let spent = Captured()
    try Flow(
      id: "accrue.presets.log-and-undo", title: "A preset logged in one tap shows a toast whose Undo deletes the expense", app: "Accrue", tags: ["money", "presets"],
      launch: AccrueLaunch.everythingDefault, coverageExemptions: .menuButtons,
      steps: [
        Step(
          "Tap Coffee, then Undo on its toast", expected: "A toast offers Undo and spending rises by €3.50; Undo removes the expense and spending is what it was."
        ) { context in
          try context.open(.overview)
          spent.text = try context.labelText(of: MoneyAccessibilityID.overviewBudget(ScenarioRecord.main))
          try context.tapPreset(Self.coffee)
          try context.waitFor(MoneyAccessibilityID.presetToastUndo)
          try context.expectChange(of: MoneyAccessibilityID.overviewBudget(ScenarioRecord.main), from: spent.text, by: Decimal(string: "3.50") ?? 0)
          try context.tap(MoneyAccessibilityID.presetToastUndo)
        } assertions: { context in
          try context.waitForAbsence(MoneyAccessibilityID.presetToastUndo)
          try context.expectChange(of: MoneyAccessibilityID.overviewBudget(ScenarioRecord.main), from: spent.text, by: 0)
        }
      ]
    ).run(in: self)
  }

  @MainActor
  func testShouldLogSeveralOfAPresetThroughTheQuantitySheet() throws {
    try Flow(
      id: "accrue.presets.quantity", title: "Logging 3 of a preset that asks how many writes one expense with the total", app: "Accrue",
      tags: ["money", "presets"], launch: AccrueLaunch.everythingDefault, coverageExemptions: .menuButtons,
      steps: [
        Step("Tap Shawarma", expected: "A sheet asks how many and shows the total.") { context in
          try context.open(.overview)
          try context.tapPreset(Self.shawarma)
        } assertions: { context in
          try context.waitFor(MoneyAccessibilityID.presetQuantityField)
          try context.expectLabel(MoneyAccessibilityID.presetQuantityTotal, contains: ["€8.00"])
        },
        Step("Ask for 3", expected: "The total reads 3 × €8.00 = €24.00.") { context in
          try context.clearAndEnter("3", into: MoneyAccessibilityID.presetQuantityField)
        } assertions: { context in
          try context.expectLabel(MoneyAccessibilityID.presetQuantityTotal, contains: ["3", "€24.00"])
        },
        Step("Log it", expected: "The list holds one expense, “3 × Shawarma”, for €24.00.") { context in
          try context.tap(MoneyAccessibilityID.presetQuantityLog)
          try context.waitForAbsence(MoneyAccessibilityID.presetQuantityLog)
        } assertions: { context in
          let row = try context.expenseRow(named: "3 × Shawarma")
          try context.expectLabel(MoneyAccessibilityID.expenseRow(row), contains: ["24.00"])
        },
      ]
    ).run(in: self)
  }

  @MainActor
  func testShouldReorderPresets() throws {
    try Flow(
      id: "accrue.presets.reorder", title: "Move Down and Move Up reorder the presets", app: "Accrue", tags: ["money", "presets"],
      launch: AccrueLaunch.everythingDefault, coverageExemptions: .menuButtons,
      steps: [
        Step("Open Presets", expected: "Coffee is listed above Shawarma.") { context in
          try context.open(.presets)
        } assertions: { context in
          try context.expectAbove(MoneyAccessibilityID.presetRow(Self.coffee), MoneyAccessibilityID.presetRow(Self.shawarma))
        },
        Step("Move Coffee down", expected: "Shawarma is above Coffee.") { context in
          try context.openMenu(of: MoneyAccessibilityID.presetRow(Self.coffee))
          try context.tap(MoneyAccessibilityID.presetRowMoveDown(Self.coffee))
        } assertions: { context in
          try context.expectAbove(MoneyAccessibilityID.presetRow(Self.shawarma), MoneyAccessibilityID.presetRow(Self.coffee))
        },
        Step("Move Coffee up", expected: "Coffee is above Shawarma again.") { context in
          try context.openMenu(of: MoneyAccessibilityID.presetRow(Self.coffee))
          try context.tap(MoneyAccessibilityID.presetRowMoveUp(Self.coffee))
        } assertions: { context in
          try context.expectAbove(MoneyAccessibilityID.presetRow(Self.coffee), MoneyAccessibilityID.presetRow(Self.shawarma))
        },
      ]
    ).run(in: self)
  }
}
