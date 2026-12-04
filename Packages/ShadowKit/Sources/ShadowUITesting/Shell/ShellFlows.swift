import ShadowCore
import XCTest

extension FlowContext {
  public func requireSpendCapValidation(file: StaticString = #filePath, line: UInt = #line) throws {
    let daily = ShellAccessibilityID.aiCapDailyField.id
    let monthly = ShellAccessibilityID.aiCapMonthlyField.id
    try replaceCap(daily, with: "0", file: file, line: line)
    try waitFor(ShellAccessibilityID.aiCapDailyIssue.id, file: file, line: line)
    try requireCapsSave(enabled: false, because: "a cap of zero is refused", file: file, line: line)
    try replaceCap(daily, with: "5", file: file, line: line)
    try replaceCap(monthly, with: "2", file: file, line: line)
    try reveal(ShellAccessibilityID.aiCapDailyIssue.id, file: file, line: line)
    try requireCapsSave(enabled: false, because: "a daily cap above the monthly one is refused", file: file, line: line)
    try replaceCap(monthly, with: "50", file: file, line: line)
    try waitForAbsence(ShellAccessibilityID.aiCapDailyIssue.id, file: file, line: line)
    try requireCapsSave(enabled: true, because: "both caps are valid", file: file, line: line)
    try tap(ShellAccessibilityID.aiCapsSave.id, file: file, line: line)
    try requireCapsSave(enabled: false, because: "the saved caps leave nothing to save", file: file, line: line)
  }

  public func openAcknowledgementsAndReturn(file: StaticString = #filePath, line: UInt = #line) throws {
    try reveal(ShellAccessibilityID.aboutAcknowledgements.id, file: file, line: line)
    try tap(ShellAccessibilityID.aboutAcknowledgements.id, file: file, line: line)
    try waitFor(ShellAccessibilityID.aboutAcknowledgementsText.id, file: file, line: line)
    try leavePushedScreen(file: file, line: line)
    try waitFor(ShellAccessibilityID.aboutAcknowledgements.id, file: file, line: line)
  }

  #if os(iOS)
    public func prepareSaveAndClearDiagnostics(file: StaticString = #filePath, line: UInt = #line) throws {
      try reveal(ShellAccessibilityID.aboutDiagnostics.id, file: file, line: line)
      try tap(ShellAccessibilityID.aboutDiagnostics.id, file: file, line: line)
      try reveal(ShellAccessibilityID.diagnosticsPrepare.id, file: file, line: line)
      try tap(ShellAccessibilityID.diagnosticsPrepare.id, file: file, line: line)
      try waitFor(ShellAccessibilityID.diagnosticsReady.id, file: file, line: line)
      try reveal(ShellAccessibilityID.diagnosticsShare.id, file: file, line: line)
      try reveal(ShellAccessibilityID.diagnosticsSave.id, file: file, line: line)
      try tap(ShellAccessibilityID.diagnosticsSave.id, file: file, line: line)
      try swipeAwayDocumentPicker(file: file, line: line)
      try waitFor(ShellAccessibilityID.diagnosticsReady.id, file: file, line: line)
      try waitForAbsence(ShellAccessibilityID.diagnosticsSaveFailure.id, timeout: 5, file: file, line: line)
      try reveal(ShellAccessibilityID.diagnosticsClear.id, file: file, line: line)
      try tap(ShellAccessibilityID.diagnosticsClear.id, file: file, line: line)
      try waitFor(ShellAccessibilityID.diagnosticsPrepare.id, file: file, line: line)
      try waitForAbsence(ShellAccessibilityID.diagnosticsReady.id, file: file, line: line)
    }

    private func swipeAwayDocumentPicker(file: StaticString, line: UInt) throws {
      let picker = app.navigationBars["FullDocumentManagerViewControllerNavigationBar"]
      guard picker.waitForExistence(timeout: Self.defaultTimeout) else { throw FlowExpectationFailure("The system's save sheet did not open", file: file, line: line) }
      guard app.state == .runningForeground else { throw FlowExpectationFailure("The app stopped when the save sheet opened", file: file, line: line) }
      let window = app.windows.firstMatch
      window.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.12))
        .press(forDuration: 0.05, thenDragTo: window.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.95)), withVelocity: .fast, thenHoldForDuration: 0.1)
      guard picker.waitForNonExistence(timeout: Self.defaultTimeout) else { throw FlowExpectationFailure("The system's save sheet did not close", file: file, line: line) }
    }
  #endif

  public func leavePushedScreen(file: StaticString = #filePath, line: UInt = #line) throws {
    let backs = app.navigationBars.buttons.matching(identifier: "BackButton")
    guard backs.firstMatch.waitForExistence(timeout: Self.defaultTimeout), let back = backs.allElementsBoundByIndex.last(where: \.isHittable) else {
      throw FlowExpectationFailure("No back button is on screen", file: file, line: line)
    }
    back.tap()
  }

  private func replaceCap(_ identifier: String, with text: String, file: StaticString, line: UInt) throws {
    try reveal(identifier, file: file, line: line)
    try tap(identifier, file: file, line: line)
    element(identifier).typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: 8) + text)
  }

  private func requireCapsSave(enabled: Bool, because reason: String, file: StaticString, line: UInt) throws {
    let save = try reveal(ShellAccessibilityID.aiCapsSave.id, file: file, line: line)
    guard save.wait(for: \.isEnabled, toEqual: enabled, timeout: Self.defaultTimeout) else {
      throw FlowExpectationFailure("Save Caps is \(enabled ? "disabled" : "enabled") although \(reason)", file: file, line: line)
    }
  }
}
