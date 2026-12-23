import ShadowCore
import ShadowUITesting
import XCTest

nonisolated final class AccrueDataFlows: XCTestCase {
  private static let typedWord = "DELETE"

  @MainActor
  func testShouldSaveAnExportWithoutLeavingTheScreen() throws {
    try Flow(
      id: "accrue.data.export-save", title: "An export is prepared, and Save opens the system's save panel without taking the app down", app: "Accrue",
      tags: ["data"], launch: AccrueLaunch.everythingDefault,
      steps: [
        Step("Open Data export and prepare the archive", expected: "The archive is built on this device and listed as ready, with Save and Share.") { context in
          try context.open(.settings)
          try context.press(DataAccessibilityID.settingsExport)
          try context.press(DataAccessibilityID.exportPrepare)
          try context.waitFor(DataAccessibilityID.exportReady)
        } assertions: { context in
          try context.requirePresent(DataAccessibilityID.exportSave, because: "a ready archive can be saved")
          try context.requirePresent(DataAccessibilityID.exportClear, because: "a ready archive can be cleared")
          try context.requireAbsent(DataAccessibilityID.exportFailed, because: "the export finished")
        },
        Step("Press Save", expected: "The system's save panel opens over the app, which keeps running and shows no save failure.") { context in
          XCTAssertFalse(Self.panelCancel(context).exists, "no Cancel belongs to the export screen")
          try context.press(DataAccessibilityID.exportSave)
          try context.waitUntil("the system's save panel") { Self.panelCancel(context).exists }
        } assertions: { context in
          XCTAssertEqual(context.app.state, .runningForeground, "Save leaves the app running")
          try context.requireAbsent(DataAccessibilityID.exportSaveFailure, because: "the save panel opened")
        },
        Step("Cancel the save panel", expected: "The archive is still ready to save, share or clear, and nothing reports a failure.") { context in
          Self.panelCancel(context).tapOrClick()
          try context.waitFor(DataAccessibilityID.exportReady)
        } assertions: { context in
          try context.requirePresent(DataAccessibilityID.exportSave, because: "cancelling saves nothing and keeps the archive")
          try context.requireAbsent(DataAccessibilityID.exportSaveFailure, because: "a cancelled save is not a failure")
        },
        Step("Clear the archive", expected: "The archive is removed and the screen offers to prepare one again.") { context in
          try context.press(DataAccessibilityID.exportClear)
          try context.waitFor(DataAccessibilityID.exportPrepare)
        } assertions: { context in
          try context.requireAbsent(DataAccessibilityID.exportReady, because: "the archive was cleared")
        },
      ]
    ).run(in: self)
  }

  @MainActor
  func testShouldDeleteTheVaultOnlyAfterTheTypedWordAndStayEmptyOnRelaunch() throws {
    try Flow(
      id: "accrue.data.delete-vault", title: "Deleting the vault needs both statements, the typed word and a last answer, and the vault stays empty on relaunch", app: "Accrue",
      tags: ["data"], launch: UITestLaunch(scenario: "everything-default", vault: .disk),
      steps: [
        Step("Open Delete your data", expected: "The two statements are offered and Continue is disabled until both are ticked.") { context in
          try context.open(.settings)
          try context.press(DataAccessibilityID.settingsDelete)
          try context.waitFor(DataAccessibilityID.deleteContinue)
        } assertions: { context in
          XCTAssertFalse(context.element(DataAccessibilityID.deleteContinue).isEnabled, "Continue waits for both statements")
        },
        Step("Tick both statements and continue", expected: "The typed-word confirmation appears, with Delete Everything disabled.") { context in
          try context.flip(DataAccessibilityID.deleteAcknowledge("permanent"))
          XCTAssertFalse(context.element(DataAccessibilityID.deleteContinue).isEnabled, "one statement is not enough")
          try context.flip(DataAccessibilityID.deleteAcknowledge("exported"))
          try context.press(DataAccessibilityID.deleteContinue)
          try context.waitFor(DataAccessibilityID.deleteTyped)
        } assertions: { context in
          XCTAssertFalse(context.element(DataAccessibilityID.deleteConfirm).isEnabled, "nothing is typed yet")
        },
        Step("Type most of the word", expected: "Delete Everything stays disabled while the word is incomplete.") { context in
          try context.type(String(Self.typedWord.dropLast()), into: DataAccessibilityID.deleteTyped)
        } assertions: { context in
          XCTAssertFalse(context.element(DataAccessibilityID.deleteConfirm).isEnabled, "an incomplete word does not confirm")
        },
        Step("Finish the word and ask to delete, then dismiss it", expected: "The last question appears; dismissing it returns to the confirmation with nothing erased.") {
          context in
          try context.type(String(Self.typedWord.suffix(1)) + "\n", into: DataAccessibilityID.deleteTyped)
          try context.waitFor(DataAccessibilityID.deleteDialogDelete)
          switch context.device.kind {
          case .phone, .pad:
            let dismiss = context.app.otherElements["PopoverDismissRegion"]
            XCTAssertTrue(dismiss.waitForExistence(timeout: FlowContext.defaultTimeout), "the dialog is a popover whose dismiss region is the way out")
            dismiss.tap()
          case .mac: try context.tap(DataAccessibilityID.deleteDialogKeep)
          }
          try context.waitForAbsence(DataAccessibilityID.deleteDialogDelete)
        } assertions: { context in
          try context.requirePresent(DataAccessibilityID.deleteTyped, because: "keeping the data leaves the confirmation open")
          try context.requireAbsent(DataAccessibilityID.deleteDeleting, because: "nothing was started")
        },
        Step("Stop here and start again", expected: "Stopping clears the statements and says nothing was erased.") { context in
          try context.press(DataAccessibilityID.deleteStop)
          try context.tap(DataAccessibilityID.deleteStopDialogStop)
          try context.waitFor(DataAccessibilityID.deleteStopped)
        } assertions: { context in
          XCTAssertFalse(context.element(DataAccessibilityID.deleteContinue).isEnabled, "the statements were cleared")
        },
        Step("Confirm again and delete", expected: "Everything is erased, a notice says so, and onboarding starts again from its welcome.") { context in
          try context.flip(DataAccessibilityID.deleteAcknowledge("permanent"))
          try context.flip(DataAccessibilityID.deleteAcknowledge("exported"))
          try context.press(DataAccessibilityID.deleteContinue)
          try context.type(Self.typedWord, into: DataAccessibilityID.deleteTyped)
          try context.press(DataAccessibilityID.deleteConfirm)
          try context.tap(DataAccessibilityID.deleteDialogDelete)
          try context.tap(DataAccessibilityID.noticeOk)
          try context.waitFor(OnboardingAccessibilityID.welcomeTitle)
        } assertions: { context in
          try context.requireAbsent(DataAccessibilityID.deleteTyped, because: "the screen went with the old vault")
        },
        Step("Relaunch the app", expected: "The vault is still empty: onboarding shows again and nothing is seeded back.") { context in
          try context.relaunch()
          try context.waitFor(OnboardingAccessibilityID.welcomeTitle)
        } assertions: { context in
          try context.requireAbsent(AccrueScreen.overview.anchor, because: "an empty vault has no app to show")
        },
      ]
    ).run(in: self)
  }

  @MainActor
  func testShouldRestoreAnExportIntoAnEmptyVault() throws {
    try Flow(
      id: "accrue.data.restore-round-trip", title: "An export is read, can be cancelled, and restores into an empty vault", app: "Accrue", tags: ["data", "onboarding"],
      launch: AccrueLaunch.fresh,
      steps: [
        Step("Choose to restore, then cancel", expected: "The export is read and its contents shown; cancelling leaves onboarding as it was.") { context in
          try context.waitFor(OnboardingAccessibilityID.welcomeTitle)
          try context.tap(OnboardingAccessibilityID.welcomeRestore)
          try context.waitFor(DataAccessibilityID.restoreConfirm)
          try context.requirePresent(DataAccessibilityID.restoreSyncNote, because: "the confirmation warns about joining old storage")
          try context.tap(DataAccessibilityID.restoreCancel)
          try context.waitForAbsence(DataAccessibilityID.restoreConfirm)
        } assertions: { context in
          try context.requirePresent(OnboardingAccessibilityID.welcomeRestore, because: "cancelling restores nothing")
          try context.requirePresent(OnboardingAccessibilityID.welcomeTitle, because: "the vault is still empty")
        },
        Step("Restore the export", expected: "The records come back, onboarding gives way to the app, and Budgets and Savings show the restored months.") { context in
          try context.tap(OnboardingAccessibilityID.welcomeRestore)
          try context.tap(DataAccessibilityID.restoreConfirm)
          try context.waitForAbsence(OnboardingAccessibilityID.welcomeRestore)
          try context.open(.budgets)
        } assertions: { context in
          try context.expectLabel(MoneyAccessibilityID.budgetRow(ScenarioRecord.main), contains: ["€1,500.00"])
          try context.expectLabel(MoneyAccessibilityID.budgetRow(ScenarioRecord.id(.budget, "money-history", "trip")), contains: ["Copenhagen weekend"])
          try context.open(.savings)
          try context.expectLabel(MoneyAccessibilityID.savingsStanding("EUR"), contains: ["€584.00"])
          try context.requireAbsent(OnboardingAccessibilityID.welcomeTitle, because: "the vault holds the export, and this device was welcomed")
          try context.requireAbsent(DataAccessibilityID.restoreFailed, because: "the restore finished")
        },
      ]
    ).run(in: self)
  }

  @MainActor
  func testShouldOfferRestoreWhileSyncIsInert() throws {
    try Flow(
      id: "accrue.data.restore-offer", title: "Restoring an export is offered on a fresh install while sync is inert", app: "Accrue", tags: ["data", "onboarding"],
      launch: AccrueLaunch.fresh,
      steps: [
        Step("Open onboarding on an empty vault", expected: "The welcome offers to restore an export, with no note that sync is still checking.") { context in
          try context.waitFor(OnboardingAccessibilityID.welcomeTitle)
        } assertions: { context in
          try context.requirePresent(OnboardingAccessibilityID.welcomeRestore, because: "sync that never runs here has nothing to bring")
          try context.requireAbsent(OnboardingAccessibilityID.welcomeRestoreWaiting, because: "inert sync has settled")
        }
      ]
    ).run(in: self)
  }

  @MainActor
  private static func panelCancel(_ context: FlowContext) -> XCUIElement {
    switch context.device.kind {
    case .phone, .pad: context.app.navigationBars.buttons["Cancel"].firstMatch
    case .mac: context.app.sheets.buttons["Cancel"].firstMatch
    }
  }
}
