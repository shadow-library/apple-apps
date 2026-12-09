import Foundation
import ShadowDesignSystem
import Testing

@testable import Memoir

@MainActor
@Suite("TodayUndo", TestTimeLimit.quick)
struct TodayUndoTests {
  private final class Runs {
    var count = 0
  }

  private func toast(runs: Runs, id: String = "undoable", identifier: String? = TodayAccessibilityID.toastUndo) -> ShadowToast {
    ShadowToast(
      LocalizedStringResource("Skipped"), action: ShadowToastButton(LocalizedStringResource("Undo"), identifier: identifier) { runs.count += 1 }, id: id)
  }

  private func registered(_ toasts: ShadowToastCenter, _ undoManager: UndoManager) {
    TodayUndo.sync(toasts, with: undoManager)
  }

  private func manager() -> UndoManager { UndoManager() }

  @Test("should register an undo while a toast with Undo shows")
  func registersWhileShowing() {
    let toasts = ShadowToastCenter()
    let undoManager = manager()
    toasts.show(toast(runs: Runs()))

    registered(toasts, undoManager)

    #expect(undoManager.canUndo)
  }

  @Test("should run the toast's action once when the window undoes")
  func runsTheActionOnce() {
    let runs = Runs()
    let toasts = ShadowToastCenter()
    let undoManager = manager()
    toasts.show(toast(runs: runs))
    registered(toasts, undoManager)

    undoManager.undo()

    #expect(runs.count == 1)
    #expect(!undoManager.canUndo)
    #expect(!undoManager.canRedo)
  }

  @Test("should drop the registration once the toast has gone")
  func dropsAfterExpiry() {
    let runs = Runs()
    let toasts = ShadowToastCenter()
    let undoManager = manager()
    let showing = toast(runs: runs)
    toasts.show(showing)
    registered(toasts, undoManager)

    toasts.dismiss(id: showing.id)
    registered(toasts, undoManager)
    undoManager.undo()

    #expect(runs.count == 0)
  }

  @Test("should drop the registration once the toast's own Undo was tapped")
  func dropsAfterTap() {
    let runs = Runs()
    let toasts = ShadowToastCenter()
    let undoManager = manager()
    let showing = toast(runs: runs)
    toasts.show(showing)
    registered(toasts, undoManager)

    showing.action?.perform()
    toasts.dismiss(id: showing.id)
    registered(toasts, undoManager)
    undoManager.undo()

    #expect(runs.count == 1)
  }

  @Test("should register nothing for a toast without the Today Undo action")
  func ignoresOtherToasts() {
    let toasts = ShadowToastCenter()
    let undoManager = manager()
    toasts.show(toast(runs: Runs(), identifier: nil))

    registered(toasts, undoManager)

    #expect(!undoManager.canUndo)
  }

  @Test("should leave a preset's logged toast on Today to its own Undo button, and drop a quest's Undo once it shows")
  func ignoresPresetToasts() throws {
    let runs = Runs()
    let toasts = ShadowToastCenter()
    let undoManager = manager()
    toasts.show(toast(runs: runs))
    registered(toasts, undoManager)
    let logger = ExpensePresetLogger(context: try MemoirScreenContext.inMemory())

    toasts.dismissAll()
    toasts.show(logger.loggedToast(name: "Coffee", expense: UUID()))
    registered(toasts, undoManager)
    undoManager.undo()

    #expect(toasts.current?.action?.identifier == MoneyAccessibilityID.presetToastUndo)
    #expect(runs.count == 0)
  }
}
