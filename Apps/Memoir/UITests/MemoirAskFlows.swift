import ShadowCore
import ShadowUITesting
import XCTest

nonisolated final class MemoirAskFlows: XCTestCase {
  private static let everything = UITestLaunch(scenario: "everything-default")
  private static let weekQuestion = "How was my week?"
  private static let spendingQuestion = "How did my spending go this month?"
  private static let resultPrefix = AskAccessibilityID.result("")
  private static let suggestionPrefix = AskAccessibilityID.suggestion("")
  private static let generalSuggestion = "shift-time"
  private static let spendingSuggestion = "adjust-duration"

  @MainActor
  func testShouldAskOnlyOnceTheCallConsentIsAllowed() throws {
    try Flow(
      id: "memoir.ask.deny-then-allow", title: "Asking without consent opens the consent sheet; declining sends nothing and allowing answers the held question", app: "Memoir",
      tags: ["ask", "consent"], launch: Self.everything,
      steps: [
        Step("Open Ask", expected: "The composer is offered with the provider ready, no consent given and a note that asking opens a request first.") { context in
          try context.openReflect("ask")
          try context.waitFor(AskAccessibilityID.question)
        } assertions: { context in
          try context.requirePresent(AskAccessibilityID.consentNote, because: "no consent is given yet")
          try context.requireAbsent(AskAccessibilityID.providerCallout, because: "the scripted provider is usable")
          try context.requireValue(AskAccessibilityID.consent("call"), "0", because: "no consent is given yet")
        },
        Step("Ask and decline", expected: "The keyboard goes down, the consent sheet opens, and declining asks nothing and keeps the question.") { context in
          try context.type(Self.weekQuestion, into: AskAccessibilityID.question)
          if context.device.kind == .phone { XCTAssertTrue(context.app.keyboards.firstMatch.exists, "the keyboard is up while the question is typed") }
          try context.press(AskAccessibilityID.submit)
          try context.waitFor(ShellAccessibilityID.consentContent.id)
          try context.tap(ShellAccessibilityID.consentDeny.id)
          try context.waitForAbsence(ShellAccessibilityID.consentContent.id)
        } assertions: { context in
          XCTAssertTrue(context.app.keyboards.firstMatch.waitForNonExistence(timeout: 10), "submitting puts the keyboard away")
          XCTAssertEqual(context.element(AskAccessibilityID.question).value as? String, Self.weekQuestion, "declining keeps the question")
          try context.requireNoIdentifier(withPrefix: Self.resultPrefix, because: "nothing was asked")
          try context.requireAbsent(AskAccessibilityID.activeCard, because: "nothing was queued")
          try context.requireValue(AskAccessibilityID.consent("call"), "0", because: "the consent was declined")
        },
        Step("Ask again and allow", expected: "Allowing asks the question, an answer card appears and the consent shows as given.") { context in
          try context.press(AskAccessibilityID.submit)
          try context.waitFor(ShellAccessibilityID.consentContent.id)
          try context.tap(ShellAccessibilityID.consentAllow.id)
          try context.waitForAbsence(ShellAccessibilityID.consentContent.id)
          try context.waitUntil("an answer card") { context.hasIdentifier(withPrefix: Self.resultPrefix) }
        } assertions: { context in
          try context.requireValue(AskAccessibilityID.consent("call"), "1", because: "the consent was allowed")
          try context.requireAbsent(AskAccessibilityID.consentNote, because: "the consent is given")
          XCTAssertEqual(context.element(AskAccessibilityID.question).value as? String ?? "", "", "the asked question is cleared")
          XCTAssertTrue(context.hasSuggestion(ending: Self.generalSuggestion), "a general question gets the general answer")
        },
      ]
    ).run(in: self)
  }

  @MainActor
  func testShouldGrantAndWithdrawEachConsentOnItsOwn() throws {
    try Flow(
      id: "memoir.ask.consent-switches", title: "Each kind of data is allowed or declined on its own and withdrawn without a sheet", app: "Memoir", tags: ["ask", "consent"],
      launch: Self.everything,
      steps: [
        Step("Allow the call consent from its switch", expected: "The consent sheet opens, allowing it turns the switch on and the other two stay off.") { context in
          try context.openReflect("ask")
          try context.flip(AskAccessibilityID.consent("call"))
          try context.waitFor(ShellAccessibilityID.consentContent.id)
          try context.tap(ShellAccessibilityID.consentAllow.id)
          try context.waitForAbsence(ShellAccessibilityID.consentContent.id)
        } assertions: { context in
          try context.requireValue(AskAccessibilityID.consent("call"), "1", because: "it was allowed")
          try context.requireValue(AskAccessibilityID.consent("journal"), "0", because: "each kind is its own decision")
          try context.requireValue(AskAccessibilityID.consent("health"), "0", because: "each kind is its own decision")
        },
        Step("Decline the health consent", expected: "Declining leaves the health switch off.") { context in
          try context.flip(AskAccessibilityID.consent("health"))
          try context.waitFor(ShellAccessibilityID.consentContent.id)
          try context.tap(ShellAccessibilityID.consentDeny.id)
          try context.waitForAbsence(ShellAccessibilityID.consentContent.id)
        } assertions: { context in
          try context.requireValue(AskAccessibilityID.consent("health"), "0", because: "it was declined")
          try context.requireValue(AskAccessibilityID.consent("call"), "1", because: "declining one leaves another")
        },
        Step("Withdraw the call consent", expected: "Turning the switch off withdraws it at once, with no sheet, and asking needs the consent again.") { context in
          try context.flip(AskAccessibilityID.consent("call"))
          try context.requireValue(AskAccessibilityID.consent("call"), "0", because: "it was withdrawn")
        } assertions: { context in
          try context.requireAbsent(ShellAccessibilityID.consentContent.id, because: "withdrawing asks nothing")
          try context.requirePresent(AskAccessibilityID.consentNote, because: "the call consent is gone again")
        },
      ]
    ).run(in: self)
  }

  @MainActor
  func testShouldAnswerASpendingQuestionAboutSpending() throws {
    try Flow(
      id: "memoir.ask.spending-answer", title: "A spending question gets the spending answer, a general one the general answer, and the keyboard goes down on submit",
      app: "Memoir",
      tags: ["ask"], launch: Self.everything,
      steps: [
        Step("Allow the call consent", expected: "The call consent is on, so questions go straight to the model.") { context in
          try context.openReflect("ask")
          try context.flip(AskAccessibilityID.consent("call"))
          try context.tap(ShellAccessibilityID.consentAllow.id)
          try context.waitForAbsence(ShellAccessibilityID.consentContent.id)
        } assertions: { context in
          try context.requireValue(AskAccessibilityID.consent("call"), "1", because: "it was allowed")
        },
        Step("Ask about spending", expected: "The keyboard goes down on submit and the answer is the spending one, not the week's quest pattern.") { context in
          try context.type(Self.spendingQuestion, into: AskAccessibilityID.question)
          if context.device.kind == .phone { XCTAssertTrue(context.app.keyboards.firstMatch.exists, "the keyboard is up while the question is typed") }
          try context.press(AskAccessibilityID.submit)
          try context.waitUntil("an answer card") { context.hasIdentifier(withPrefix: Self.resultPrefix) }
        } assertions: { context in
          XCTAssertTrue(context.app.keyboards.firstMatch.waitForNonExistence(timeout: 10), "submitting puts the keyboard away")
          try context.waitUntil("the spending answer's suggestion") { context.hasSuggestion(ending: Self.spendingSuggestion) }
          XCTAssertFalse(context.hasSuggestion(ending: Self.generalSuggestion), "a spending question is not answered with the quest pattern")
        },
        Step("Ask a general question", expected: "A question that does not name spending gets the general answer beside the first.") { context in
          try context.type(Self.weekQuestion, into: AskAccessibilityID.question)
          try context.press(AskAccessibilityID.submit)
          try context.waitUntil("the general answer's suggestion") { context.hasSuggestion(ending: Self.generalSuggestion) }
        } assertions: { context in
          XCTAssertTrue(context.app.keyboards.firstMatch.waitForNonExistence(timeout: 10), "submitting puts the keyboard away")
          XCTAssertTrue(context.hasSuggestion(ending: Self.spendingSuggestion), "the first answer stays")
        },
      ]
    ).run(in: self)
  }

  @MainActor
  func testShouldReadAsTheOwnersAppWhileScripted() throws {
    try Flow(
      id: "memoir.ask.owner-wording", title: "A scripted launch asks consent of the provider and Diagnostics does not call it the demo", app: "Memoir",
      tags: ["ask", "consent", "diagnostics"],
      launch: Self.everything, devices: [.phone],
      steps: [
        Step("Ask for a consent", expected: "The consent sheet names the provider, not the demo.") { context in
          try context.openReflect("ask")
          try context.flip(AskAccessibilityID.consent("call"))
          try context.waitFor(ShellAccessibilityID.consentContent.id)
        } assertions: { context in
          XCTAssertTrue(
            context.app.descendants(matching: .any).matching(NSPredicate(format: "label == %@", "Send this to Anthropic?")).firstMatch.exists,
            "the sheet is titled for the provider")
          try context.tap(ShellAccessibilityID.consentDeny.id)
        },
        Step("Open Diagnostics", expected: "The diagnostics screen carries no demo notice.") { context in
          try context.returnToRoot()
          try context.openSettings()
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
  fileprivate func hasSuggestion(ending suffix: String) -> Bool {
    identifiers(withPrefix: AskAccessibilityID.suggestion("")).contains { $0.identifier.hasSuffix(suffix) }
  }
}
