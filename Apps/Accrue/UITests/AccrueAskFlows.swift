import ShadowCore
import ShadowUITesting
import XCTest

nonisolated final class AccrueAskFlows: XCTestCase {
  private static let generalQuestion = "Where did my money go this month?"
  private static let savingQuestion = "How can I spend less this month?"
  private static let resultPrefix = AskAccessibilityID.result("")
  private static let generalSuggestion = "review-category"
  private static let savingSuggestion = "adjust-budget"

  @MainActor
  func testShouldAskOnlyOnceTheConsentIsAllowed() throws {
    try Flow(
      id: "accrue.ask.deny-then-allow", title: "Asking without consent opens the consent sheet; declining sends nothing and allowing answers the held question", app: "Accrue",
      tags: ["ask", "consent"], launch: AccrueLaunch.moneyHistory,
      steps: [
        Step("Open Ask", expected: "The composer is offered with the provider ready, no consent given and a note that asking opens a request first.") { context in
          try context.open(.ask)
          try context.waitFor(AskAccessibilityID.question)
        } assertions: { context in
          try context.requirePresent(AskAccessibilityID.consentNote, because: "no consent is given yet")
          try context.requireAbsent(AskAccessibilityID.providerCallout, because: "the scripted provider is usable")
          try context.requireValue(AskAccessibilityID.consent, "0", because: "no consent is given yet")
        },
        Step("Ask and decline", expected: "The keyboard goes down, the consent sheet opens, and declining asks nothing and keeps the question.") { context in
          try context.type(Self.generalQuestion, into: AskAccessibilityID.question)
          if context.device.kind == .phone { XCTAssertTrue(context.app.keyboards.firstMatch.exists, "the keyboard is up while the question is typed") }
          try context.press(AskAccessibilityID.submit)
          try context.waitFor(ShellAccessibilityID.consentContent.id)
          try context.tap(ShellAccessibilityID.consentDeny.id)
          try context.waitForAbsence(ShellAccessibilityID.consentContent.id)
        } assertions: { context in
          XCTAssertTrue(context.app.keyboards.firstMatch.waitForNonExistence(timeout: 10), "submitting puts the keyboard away")
          XCTAssertEqual(context.element(AskAccessibilityID.question).value as? String, Self.generalQuestion, "declining keeps the question")
          try context.requireNoIdentifier(withPrefix: Self.resultPrefix, because: "nothing was asked")
          try context.requireAbsent(AskAccessibilityID.activeCard, because: "nothing was queued")
          try context.requireValue(AskAccessibilityID.consent, "0", because: "the consent was declined")
        },
        Step("Ask again and allow", expected: "Allowing asks the question, an answer card appears and the consent shows as given.") { context in
          try context.press(AskAccessibilityID.submit)
          try context.waitFor(ShellAccessibilityID.consentContent.id)
          try context.tap(ShellAccessibilityID.consentAllow.id)
          try context.waitForAbsence(ShellAccessibilityID.consentContent.id)
          try context.waitUntil("an answer card") { context.hasIdentifier(withPrefix: Self.resultPrefix) }
        } assertions: { context in
          try context.requireValue(AskAccessibilityID.consent, "1", because: "the consent was allowed")
          try context.requireAbsent(AskAccessibilityID.consentNote, because: "the consent is given")
          XCTAssertEqual(context.element(AskAccessibilityID.question).value as? String ?? "", "", "the asked question is cleared")
          XCTAssertTrue(context.hasSuggestion(ending: Self.generalSuggestion), "a general question suggests a category to review")
        },
      ]
    ).run(in: self)
  }

  @MainActor
  func testShouldGrantAndWithdrawTheConsentFromItsSwitch() throws {
    try Flow(
      id: "accrue.ask.consent-switch", title: "The consent is given through its sheet and withdrawn without one", app: "Accrue", tags: ["ask", "consent"],
      launch: AccrueLaunch.moneyHistory,
      steps: [
        Step("Turn the consent on", expected: "The consent sheet opens, and allowing it turns the switch on.") { context in
          try context.open(.ask)
          try context.allowConsent()
        } assertions: { context in
          try context.requireValue(AskAccessibilityID.consent, "1", because: "it was allowed")
        },
        Step("Withdraw it", expected: "Turning the switch off withdraws it at once, with no sheet, and asking needs the consent again.") { context in
          try context.flip(AskAccessibilityID.consent)
        } assertions: { context in
          try context.requireValue(AskAccessibilityID.consent, "0", because: "it was withdrawn")
          try context.requireAbsent(ShellAccessibilityID.consentContent.id, because: "withdrawing asks nothing")
          try context.requirePresent(AskAccessibilityID.consentNote, because: "the consent is gone again")
        },
      ]
    ).run(in: self)
  }

  @MainActor
  func testShouldAnswerASavingQuestionWithABudget() throws {
    try Flow(
      id: "accrue.ask.spending-answer", title: "A question about spending less suggests a budget, a general one a category to review, and the keyboard goes down on submit",
      app: "Accrue",
      tags: ["ask"], launch: AccrueLaunch.moneyHistory,
      steps: [
        Step("Allow the consent", expected: "The consent is on, so questions go straight to the model.") { context in
          try context.open(.ask)
          try context.allowConsent()
        } assertions: { context in
          try context.requireValue(AskAccessibilityID.consent, "1", because: "it was allowed")
        },
        Step("Ask how to spend less", expected: "The keyboard goes down on submit and the answer suggests adjusting a budget, not reviewing a category.") { context in
          try context.type(Self.savingQuestion, into: AskAccessibilityID.question)
          if context.device.kind == .phone { XCTAssertTrue(context.app.keyboards.firstMatch.exists, "the keyboard is up while the question is typed") }
          try context.press(AskAccessibilityID.submit)
          try context.waitUntil("an answer card") { context.hasIdentifier(withPrefix: Self.resultPrefix) }
        } assertions: { context in
          XCTAssertTrue(context.app.keyboards.firstMatch.waitForNonExistence(timeout: 10), "submitting puts the keyboard away")
          try context.waitUntil("the suggestion to adjust a budget") { context.hasSuggestion(ending: Self.savingSuggestion) }
          XCTAssertFalse(context.hasSuggestion(ending: Self.generalSuggestion), "a question about spending less is not answered with the general suggestion")
        },
        Step("Ask a general question", expected: "A question about where the money went suggests a category to review, beside the first answer.") { context in
          try context.type(Self.generalQuestion, into: AskAccessibilityID.question)
          try context.press(AskAccessibilityID.submit)
          try context.waitUntil("the suggestion to review a category") { context.hasSuggestion(ending: Self.generalSuggestion) }
        } assertions: { context in
          XCTAssertTrue(context.app.keyboards.firstMatch.waitForNonExistence(timeout: 10), "submitting puts the keyboard away")
          XCTAssertTrue(context.hasSuggestion(ending: Self.savingSuggestion), "the first answer stays")
        },
      ]
    ).run(in: self)
  }

  @MainActor
  func testShouldReadAsTheOwnersAppWhileScripted() throws {
    try Flow(
      id: "accrue.ask.owner-wording", title: "A scripted launch asks consent of the provider and Diagnostics does not call it the demo", app: "Accrue",
      tags: ["ask", "consent", "diagnostics"],
      launch: AccrueLaunch.moneyHistory, devices: [.phone],
      steps: [
        Step("Ask for a consent", expected: "The consent sheet names the provider, not the demo.") { context in
          try context.open(.ask)
          try context.flip(AskAccessibilityID.consent)
          try context.waitFor(ShellAccessibilityID.consentContent.id)
        } assertions: { context in
          XCTAssertTrue(
            context.app.descendants(matching: .any).matching(NSPredicate(format: "label == %@", "Send this to Anthropic?")).firstMatch.exists,
            "the sheet is titled for the provider")
          try context.tap(ShellAccessibilityID.consentDeny.id)
        },
        Step("Open Diagnostics", expected: "The diagnostics screen carries no demo notice.") { context in
          try context.open(.settings)
          try context.press(SettingsAccessibilityID.rootAbout)
          try context.press(ShellAccessibilityID.aboutDiagnostics.id)
          try context.waitFor(ShellAccessibilityID.diagnosticsPrepare.id)
        } assertions: { context in
          try context.requireAbsent(ShellAccessibilityID.diagnosticsDemoNotice.id, because: "a scenario launch is not the demo")
        },
      ]
    ).run(in: self)
  }
}

extension FlowContext {
  fileprivate func allowConsent(file: StaticString = #filePath, line: UInt = #line) throws {
    try flip(AskAccessibilityID.consent, file: file, line: line)
    try waitFor(ShellAccessibilityID.consentContent.id, file: file, line: line)
    try tap(ShellAccessibilityID.consentAllow.id, file: file, line: line)
    try waitForAbsence(ShellAccessibilityID.consentContent.id, file: file, line: line)
  }

  fileprivate func hasSuggestion(ending suffix: String) -> Bool {
    identifiers(withPrefix: AskAccessibilityID.suggestion("")).contains { $0.identifier.hasSuffix(suffix) }
  }
}
