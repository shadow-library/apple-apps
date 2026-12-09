import ShadowCore
import ShadowUITesting
import XCTest

nonisolated final class MemoirDailyLoopFlows: XCTestCase {
  private static let everything = UITestLaunch(scenario: "everything-default")
  private static let veteran = UITestLaunch(scenario: "veteran")
  private static let rescheduleCap = UITestLaunch(scenario: "reschedule-cap")
  private static let zone = TimeZone(identifier: "Europe/Berlin")
  // The segments carry no identifiers (buttons on iOS, radio buttons on the Mac); this is the position of `HeroTab.cosmetics` in `HeroTab.allCases`.
  private static let cosmeticsSegment = 3
  private static let timePickerParts: [CoverageExemption] = [.descendants(of: .datePicker), .macDatePickerStepper]

  @MainActor
  func testShouldCompleteAQuestFromItsCheck() throws {
    let memo = Memo()
    try Flow(
      id: "memoir.today.complete", title: "The check completes a quest and the action sheet no longer offers it", app: "Memoir", tags: ["today", "daily-loop"],
      launch: Self.everything,
      steps: [
        Step("Press the check", expected: "The check is spent and the quest stays on the board.", audit: .skip) { context in
          memo.key = try context.firstQuestKey()
          XCTAssertTrue(context.isEnabled(TodayAccessibilityID.questsRowCheck(memo.key)), "an open quest can be completed from its check")
          try context.reveal(TodayAccessibilityID.questsRowCheck(memo.key))
          try context.tap(TodayAccessibilityID.questsRowCheck(memo.key))
        } assertions: { context in
          try context.waitUntil("the check to be spent") { !context.isEnabled(TodayAccessibilityID.questsRowCheck(memo.key)) }
          try context.requirePresent(TodayAccessibilityID.questsRowActions(memo.key), because: "a completed quest keeps its row")
          try context.requireAbsent(TodayAccessibilityID.questsRowState(memo.key), because: "a kept quest is not closed")
        },
        Step("Open its actions", expected: "Complete is no longer offered, and a reason can be attached to what was recorded.", audit: .skip) { context in
          try context.openQuestActions(memo.key)
        } assertions: { context in
          XCTAssertFalse(context.isEnabled(TodayAccessibilityID.actionSheetMenu("complete")), "a completed quest cannot be completed again")
          try context.requirePresent(TodayAccessibilityID.actionSheetMenu("attachReason"), because: "something is recorded to attach a reason to")
          try context.closeQuestActions()
        },
      ]
    ).run(in: self)
  }

  @MainActor
  func testShouldRecordAPartialWithItsReason() throws {
    let memo = Memo()
    try Flow(
      id: "memoir.today.partial", title: "A partial keeps the quest on the board with the reason and note given", app: "Memoir", tags: ["today", "daily-loop"],
      launch: Self.everything,
      steps: [
        Step("Choose Partial and give a reason", expected: "The sheet opens its partial step, and the chosen reason is selected.", audit: .skip) { context in
          memo.key = try context.firstQuestKey()
          try context.openQuestActions(memo.key)
          try context.chooseQuestAction("partial", step: "partial")
          try context.tap(TodayAccessibilityID.actionSheetReason("too_tired"))
          try context.type("Slept badly", into: TodayAccessibilityID.actionSheetNote)
        } assertions: { context in
          try context.requireSelected(TodayAccessibilityID.actionSheetReason("too_tired"))
        },
        Step("Save the partial", expected: "The sheet closes and the quest is recorded rather than open.", audit: .skip) { context in
          try context.confirmSheet(TodayAccessibilityID.actionSheetPartialConfirm)
          try context.waitForAbsence(TodayAccessibilityID.actionSheetStep("partial"))
        } assertions: { context in
          try context.requireAbsent(TodayAccessibilityID.actionSheetProblem, because: "the partial saved")
          try context.waitUntil("the check to be spent") { !context.isEnabled(TodayAccessibilityID.questsRowCheck(memo.key)) }
          try context.requireAbsent(TodayAccessibilityID.questsRowState(memo.key), because: "a partial keeps the streak and is not a closed quest")
        },
      ]
    ).run(in: self)
  }

  @MainActor
  func testShouldPostponeAQuestAndUndoItFromTheToast() throws {
    let memo = Memo()
    try Flow(
      id: "memoir.today.postpone-undo", title: "Postponing closes the quest for today and Undo opens it again", app: "Memoir", tags: ["today", "daily-loop"],
      launch: Self.everything,
      steps: [
        Step("Postpone the first quest", expected: "The row closes and an Undo toast appears.", audit: .skip) { context in
          memo.key = try context.firstQuestKey()
          try context.openQuestActions(memo.key)
          try context.chooseQuestAction("postpone", step: "postpone")
          try context.confirmSheet(TodayAccessibilityID.actionSheetPostponeConfirm)
          try context.waitFor(TodayAccessibilityID.toastUndo)
        } assertions: { context in
          try context.requirePresent(TodayAccessibilityID.questsRowState(memo.key), because: "a postponed quest shows its closed state")
          XCTAssertFalse(context.isEnabled(TodayAccessibilityID.questsRowCheck(memo.key)), "a closed quest cannot be completed")
        },
        Step("Tap Undo", expected: "The quest is open again and its check works.", audit: .skip) { context in
          try context.tap(TodayAccessibilityID.toastUndo)
          try context.waitForAbsence(TodayAccessibilityID.questsRowState(memo.key))
        } assertions: { context in
          try context.waitUntil("the check to work again") { context.isEnabled(TodayAccessibilityID.questsRowCheck(memo.key)) }
        },
      ]
    ).run(in: self)
  }

  @MainActor
  func testShouldMoveAQuestInsideTheRescheduleCap() throws {
    let memo = Memo()
    try Flow(
      id: "memoir.today.reschedule", title: "A reschedule inside the cap keeps the quest open and counts against the cap", app: "Memoir", tags: ["today", "daily-loop"],
      launch: Self.veteran,
      steps: [
        Step("Reschedule the first quest", expected: "The sheet closes without asking about the cap and the quest is still open.", audit: .skip) { context in
          memo.key = try context.firstQuestKey()
          try context.openQuestActions(memo.key)
          try context.chooseQuestAction("reschedule", step: "reschedule")
          try context.confirmSheet(TodayAccessibilityID.actionSheetRescheduleConfirm)
          try context.waitForAbsence(TodayAccessibilityID.actionSheetStep("reschedule"))
        } assertions: { context in
          try context.requireAbsent(TodayAccessibilityID.actionSheetCapKeepPlan, because: "the cap is not reached")
          try context.requireAbsent(TodayAccessibilityID.questsRowState(memo.key), because: "a move inside the cap closes nothing")
          XCTAssertTrue(context.isEnabled(TodayAccessibilityID.questsRowCheck(memo.key)), "the moved quest can still be completed")
        },
        Step("Open the Planning Board", expected: "The reschedule budget counts the move.", audit: .skip, coverageExemptions: [.descendants(of: .datePicker)]) { context in
          try context.openPlanningBoard()
          try context.waitFor(PlanAccessibilityID.rescheduleCard)
        } assertions: { context in
          try context.requireText(in: PlanAccessibilityID.rescheduleCard, containing: "1 / 2", because: "one of the two moves is used")
        },
      ]
    ).run(in: self)
  }

  @MainActor
  func testShouldAskBeforeMovingAQuestPastTheRescheduleCap() throws {
    let memo = Memo()
    try Flow(
      id: "memoir.today.reschedule-cap", title: "A third move in a week asks first and is recorded as a postpone", app: "Memoir", tags: ["today", "daily-loop"],
      launch: Self.rescheduleCap,
      steps: [
        Step("Open the Planning Board", expected: "The reschedule budget shows both moves used.", audit: .skip) { context in
          try context.openPlanningBoard()
          try context.waitFor(PlanAccessibilityID.rescheduleCard)
        } assertions: { context in
          try context.requireText(in: PlanAccessibilityID.rescheduleCard, containing: "2 / 2", because: "the quest was moved on each of the last two days")
          try context.openDestination(tab: "today", destination: "today")
        },
        Step("Try to move the quest", expected: "A question names the cap before anything is written.", audit: .skip, coverageExemptions: Self.timePickerParts) {
          context in
          memo.key = try context.firstQuestKey()
          try context.openQuestActions(memo.key)
          try context.chooseQuestAction("reschedule", step: "reschedule")
          try context.confirmSheet(TodayAccessibilityID.actionSheetRescheduleConfirm)
          try context.waitFor(TodayAccessibilityID.actionSheetCapMoveAnyway)
        } assertions: { context in
          try context.requireAbsent(TodayAccessibilityID.questsRowState(memo.key), because: "nothing is written until the question is answered")
        },
        Step(
          "Keep the Plan", expected: "The question closes, the reschedule step stays and nothing is written.", audit: .skip,
          coverageExemptions: Self.timePickerParts
        ) { context in
          if context.device.kind == .mac {
            try context.tap(TodayAccessibilityID.actionSheetCapKeepPlan)
          } else {
            // The phone shows the question as a popover without its Cancel button; a tap outside it, low in the sheet, is that cancel.
            context.element(TodayAccessibilityID.actionSheetStep("reschedule")).coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.92)).tap()
          }
          try context.waitForAbsence(TodayAccessibilityID.actionSheetCapMoveAnyway)
        } assertions: { context in
          try context.requirePresent(TodayAccessibilityID.actionSheetStep("reschedule"), because: "keeping the plan leaves the sheet open")
          try context.requireAbsent(TodayAccessibilityID.questsRowState(memo.key), because: "keeping the plan closed nothing")
        },
        Step("Move It Anyway", expected: "The quest is recorded as postponed, as the question said it would be.", audit: .skip) { context in
          try context.confirmSheet(TodayAccessibilityID.actionSheetRescheduleConfirm)
          try context.waitFor(TodayAccessibilityID.actionSheetCapMoveAnyway)
          try context.tap(TodayAccessibilityID.actionSheetCapMoveAnyway)
          try context.waitForAbsence(TodayAccessibilityID.actionSheetStep("reschedule"))
        } assertions: { context in
          try context.requirePresent(TodayAccessibilityID.questsRowState(memo.key), because: "a move past the cap is a postpone")
          XCTAssertFalse(context.isEnabled(TodayAccessibilityID.questsRowCheck(memo.key)), "a postponed quest cannot be completed today")
        },
      ]
    ).run(in: self)
  }

  @MainActor
  func testShouldLockThePlanAndBreakItByPostponing() throws {
    let memo = Memo()
    try Flow(
      id: "memoir.plan.lock", title: "Locking today's plan marks its quests, and postponing one breaks the lock", app: "Memoir", tags: ["plan", "daily-loop"],
      launch: Self.veteran,
      steps: [
        Step("Lock today's plan", expected: "The Planning Board marks today locked.", audit: .skip) { context in
          try context.openPlanningBoard()
          try context.waitFor(PlanAccessibilityID.lockToggle)
          try context.requireNoIdentifier(withPrefix: PlanAccessibilityID.dayLocked(""), because: "nothing is locked yet")
          try context.tap(PlanAccessibilityID.lockToggle)
        } assertions: { context in
          try context.waitUntil("today to be marked locked") { context.hasIdentifier(withPrefix: PlanAccessibilityID.dayLocked("")) }
        },
        Step("Open Today", expected: "Today says the plan is locked and marks each quest in it.", audit: .skip) { context in
          try context.openDestination(tab: "today", destination: "today")
          memo.key = try context.firstQuestKey()
        } assertions: { context in
          try context.requirePresent(TodayAccessibilityID.questsLockActive, because: "the plan is locked")
          try context.requirePresent(TodayAccessibilityID.questsRowLocked(memo.key), because: "the quest is in the locked plan")
          try context.requireAbsent(TodayAccessibilityID.questsLockBroken, because: "nothing has broken it")
        },
        Step("Postpone a locked quest", expected: "The postpone step names the lock, and confirming breaks it.", audit: .skip) { context in
          try context.openQuestActions(memo.key)
          try context.chooseQuestAction("postpone", step: "postpone")
          try context.confirmSheet(TodayAccessibilityID.actionSheetPostponeConfirm)
          try context.waitForAbsence(TodayAccessibilityID.actionSheetStep("postpone"))
        } assertions: { context in
          try context.requirePresent(TodayAccessibilityID.questsLockBroken, because: "postponing a locked quest breaks the lock")
          try context.requireAbsent(TodayAccessibilityID.questsLockActive, because: "the lock is broken")
          try context.requirePresent(TodayAccessibilityID.questsRowState(memo.key), because: "the postponed quest is closed")
          try context.requireAbsent(TodayAccessibilityID.toastUndo, because: "a postpone that broke the lock is not offered back")
        },
      ]
    ).run(in: self)
  }

  @MainActor
  func testShouldUnlockAfterLockingThePlan() throws {
    try Flow(
      id: "memoir.plan.unlock", title: "A locked plan can be unlocked again", app: "Memoir", tags: ["plan", "daily-loop"], launch: Self.veteran,
      steps: [
        Step("Lock and unlock today's plan", expected: "Today is marked locked, then not.", audit: .skip) { context in
          try context.openPlanningBoard()
          try context.tap(PlanAccessibilityID.lockToggle)
          try context.waitUntil("today to be marked locked") { context.hasIdentifier(withPrefix: PlanAccessibilityID.dayLocked("")) }
          try context.tap(PlanAccessibilityID.lockToggle)
        } assertions: { context in
          try context.requireNoIdentifier(withPrefix: PlanAccessibilityID.dayLocked(""), because: "the plan was unlocked")
        }
      ]
    ).run(in: self)
  }

  @MainActor
  func testShouldUnlockACosmeticWithCoinsAndEquipIt() throws {
    let memo = Memo()
    let badge = HeroAccessibilityID.cosmeticsAction("theme_sunrise")
    try Flow(
      id: "memoir.hero.cosmetics", title: "A cosmetic is bought with coins after asking, then equipped", app: "Memoir", tags: ["hero", "daily-loop"], launch: Self.veteran,
      steps: [
        Step("Open the cosmetics", expected: "The coins are shown and the sunrise theme can be unlocked.", audit: .skip) { context in
          try context.openDestination(tab: "hero", destination: "hero")
          try context.waitFor(HeroAccessibilityID.screenTabs)
          let tabs = context.element(HeroAccessibilityID.screenTabs)
          context.device.choose(phone: tabs.buttons, mac: tabs.radioButtons).element(boundBy: Self.cosmeticsSegment).tapOrClick()
          try context.waitFor(HeroAccessibilityID.cosmeticsCoins)
          memo.coins = try context.number(in: HeroAccessibilityID.cosmeticsCoins)
        } assertions: { context in
          XCTAssertGreaterThanOrEqual(memo.coins, 75, "the veteran can afford the sunrise theme")
          try context.requirePresent(badge, because: "the theme is offered")
        },
        Step("Ask to unlock, then cancel", expected: "Cancel spends nothing.", audit: .skip) { context in
          try context.press(badge)
          try context.waitFor(HeroAccessibilityID.cosmeticsUnlockDialogCancel)
          try context.tap(HeroAccessibilityID.cosmeticsUnlockDialogCancel)
          try context.waitForAbsence(HeroAccessibilityID.cosmeticsUnlockDialogCancel)
        } assertions: { context in
          XCTAssertEqual(try context.number(in: HeroAccessibilityID.cosmeticsCoins), memo.coins, "cancelling spent nothing")
        },
        Step("Unlock it", expected: "The theme costs its price and can then be equipped.", audit: .skip) { context in
          try context.press(badge)
          try context.confirmSheet(HeroAccessibilityID.cosmeticsUnlockDialogUnlock)
          try context.waitUntil("the price to be paid") { (try? context.number(in: HeroAccessibilityID.cosmeticsCoins)) == memo.coins - 75 }
        } assertions: { context in
          try context.requireAbsent(HeroAccessibilityID.cosmeticsEquipped("theme_sunrise"), because: "unlocking does not equip")
          try context.requireAbsent(HeroAccessibilityID.cosmeticsWithdrawn("theme_sunrise"), because: "the purchase stood")
        },
        Step("Equip it", expected: "The theme is marked equipped and has no action left.", audit: .skip) { context in
          try context.press(badge)
          try context.waitFor(HeroAccessibilityID.cosmeticsEquipped("theme_sunrise"))
        } assertions: { context in
          try context.requireAbsent(badge, because: "an equipped cosmetic has no action")
        },
      ]
    ).run(in: self)
  }

  @MainActor
  func testShouldOfferTheReturnersChoices() throws {
    try Flow(
      id: "memoir.hero.coming-back", title: "After seven days away Today welcomes the hero back and Coming back offers its choices", app: "Memoir", tags: ["hero", "daily-loop"],
      launch: UITestLaunch(scenario: "returner"),
      steps: [
        Step("Open Today", expected: "A welcome-back card points to the recovery choices and the week.", audit: .skip) { context in
          try context.waitFor(TodayAccessibilityID.comingBackCard("returner"))
        } assertions: { context in
          try context.requirePresent(TodayAccessibilityID.comingBackSeeRecoveryChoices, because: "the card offers the choices")
          try context.requirePresent(TodayAccessibilityID.comingBackSeeTheWeek, because: "the card offers the week")
        },
        Step("See the recovery choices", expected: "The summary names where the shield went, the choices are listed, and both missed quests appear.", audit: .skip) { context in
          try context.tap(TodayAccessibilityID.comingBackSeeRecoveryChoices)
          try context.waitFor(HeroAccessibilityID.comingBackSummary)
        } assertions: { context in
          try context.requirePresent(HeroAccessibilityID.comingBackChoice("keepOneQuestToday"), because: "a returner may keep one quest today")
          try context.requirePresent(HeroAccessibilityID.comingBackChoice("reviewWeek"), because: "a returner may review the week")
          try context.waitUntil("both missed quests") { context.identifiers(withPrefix: HeroAccessibilityID.comingBackMissed("")).count == 2 }
          try context.requireText(in: HeroAccessibilityID.comingBackSummary, containing: "Morning walk", because: "the shield went to the quest with the longer run")
        },
        Step("Stage a lower intensity", expected: "Low intensity is staged for tomorrow, not put in force today.", audit: .skip) { context in
          try context.press(HeroAccessibilityID.comingBackIntensity("low_intensity"))
          try context.waitFor(HeroAccessibilityID.comingBackIntensityStaged("low_intensity"))
        } assertions: { context in
          try context.requireAbsent(HeroAccessibilityID.comingBackIntensityStaged("standard"), because: "only the chosen mode is staged")
        },
        Step("Set the choices aside", expected: "The choices give way to a note that they come back tomorrow.", audit: .skip) { context in
          try context.press(HeroAccessibilityID.comingBackNotNow)
          try context.waitFor(HeroAccessibilityID.comingBackNotNowCard)
        } assertions: { context in
          try context.requireAbsent(HeroAccessibilityID.comingBackChoice("keepOneQuestToday"), because: "the choices are set aside")
        },
        Step("Go back to Today", expected: "The welcome-back card is gone for the day.", audit: .skip) { context in
          try context.goBack()
          try context.openDestination(tab: "today", destination: "today")
          try context.waitFor(TodayAccessibilityID.screenDayName)
        } assertions: { context in
          try context.requireAbsent(TodayAccessibilityID.comingBackCard("returner"), because: "the owner set it aside")
        },
      ]
    ).run(in: self)
  }

  @MainActor
  func testShouldOpenTheNextDayAfterTheDayTurns() throws {
    let memo = Memo()
    let evening = try Self.fixed("2026-06-15T21:59:50Z")
    let morning = try Self.fixed("2026-06-15T22:00:30Z")
    try Flow(
      id: "memoir.today.day-turn", title: "After midnight the day's quests open again and can be completed", app: "Memoir", tags: ["today", "daily-loop"],
      launch: UITestLaunch(scenario: "day-turn", clock: evening, timeZone: Self.zone, vault: .disk),
      steps: [
        Step("Open Today before midnight", expected: "Both quests were kept today, so neither check works.", audit: .skip) { context in
          try context.waitFor(TodayAccessibilityID.screenDayName)
          try context.waitUntil("both quests listed") { context.questKeys().count == 2 }
          memo.keys = context.questKeys()
          memo.day = context.element(TodayAccessibilityID.screenDayName).displayedText
        } assertions: { context in
          for key in memo.keys { XCTAssertFalse(context.isEnabled(TodayAccessibilityID.questsRowCheck(key)), "a quest kept today cannot be kept again") }
        },
        Step("Relaunch after midnight", expected: "The next day opens with the same two quests, both to do.", audit: .skip) { context in
          var next = context.launch
          next.clock = morning
          try context.relaunch(with: next)
          try context.waitFor(TodayAccessibilityID.screenDayName)
          try context.waitUntil("both quests listed") { context.questKeys().count == 2 }
        } assertions: { context in
          XCTAssertNotEqual(context.element(TodayAccessibilityID.screenDayName).displayedText, memo.day, "the day moved on")
          XCTAssertEqual(Set(context.questKeys()), Set(memo.keys), "the same quests are scheduled")
          for key in memo.keys { XCTAssertTrue(context.isEnabled(TodayAccessibilityID.questsRowCheck(key)), "the new day's quest is open") }
        },
        Step("Keep one of them", expected: "That quest's check is spent and the other is still open.", audit: .skip) { context in
          try context.tap(TodayAccessibilityID.questsRowCheck(memo.keys[0]))
        } assertions: { context in
          try context.waitUntil("the check to be spent") { !context.isEnabled(TodayAccessibilityID.questsRowCheck(memo.keys[0])) }
          XCTAssertTrue(context.isEnabled(TodayAccessibilityID.questsRowCheck(memo.keys[1])), "the other quest is still open")
        },
      ]
    ).run(in: self)
  }

  private static func fixed(_ instant: String) throws -> UITestLaunchOptions.Clock {
    .fixed(try Date(instant, strategy: .iso8601), .frozen)
  }
}

@MainActor
private final class Memo {
  var key = ""
  var keys = [String]()
  var day = ""
  var coins = 0
}
