import Foundation
import ShadowCore
import ShadowUITesting
import XCTest

nonisolated class MemoirCloseFlowCase: XCTestCase {
  fileprivate static let tags = ["money", "close"]
  fileprivate static let gameTags = ["money", "close", "game"]
}

nonisolated final class MemoirCloseFlows: MemoirCloseFlowCase {
  @MainActor
  func testShouldCloseTheMonthInFrontAndKeepTheCardDismissed() throws {
    try Flow(
      id: "memoir.close.month-closes-in-front", title: "Three days after a month ends the closer closes it, once, with a card that stays dismissed",
      app: "Memoir", checklist: ["15.3"], tags: Self.gameTags, launch: try CloseLaunch.periodDue(vault: .disk),
      steps: [
        Step("Open Memoir three days after May ended", expected: "Within seconds a card shows May's outcome, its reward and its deposit.") { context in
          try CloseScreen(context).waitForToday()
        } assertions: { context in
          let screen = CloseScreen(context)
          try screen.expectLabel(CloseRecord.homeClose("2026-05-01"), contains: CloseRecord.mayReward + [CloseRecord.mayDeposit])
          try screen.expectNumber(in: TodayAccessibilityID.heroCardCoins, equals: CloseRecord.coinsAfterMay)
        },
        Step("Look for the deposit in savings", expected: "May's deposit shows in savings.") { context in
          try CloseScreen(context).openMoney()
        } assertions: { context in
          try CloseScreen(context).expectLabel(MoneyAccessibilityID.savingsMonth("2026-05-01"), contains: [CloseRecord.mayDeposit])
        },
        Step("Dismiss the card", expected: "The card goes.") { context in
          let screen = CloseScreen(context)
          try screen.openToday()
          try screen.press(MoneyAccessibilityID.gameGotIt)
        } assertions: { context in
          try context.waitForAbsence(CloseRecord.homeClose("2026-05-01"))
        },
        Step("Open Memoir again", expected: "The card does not return, the closer closes nothing twice and May's deposit is there once.") { context in
          try CloseScreen(context).relaunch()
        } assertions: { context in
          let screen = CloseScreen(context)
          try screen.expectStaysAbsent(CloseRecord.homeClose("2026-05-01"), because: "the card was dismissed on this device")
          try screen.expectNumber(in: TodayAccessibilityID.heroCardCoins, equals: CloseRecord.coinsAfterMay)
          try screen.openMoney()
          try screen.expectStaysAbsent(MoneyAccessibilityID.gameGotIt, because: "no close is left unseen")
          try screen.expectLabel(MoneyAccessibilityID.savingsMonth("2026-05-01"), contains: [CloseRecord.mayDeposit])
        },
      ]
    ).run(in: self)
  }

  @MainActor
  func testShouldCloseOnTheNextForegroundOnly() throws {
    let started = CloseMemo()
    try Flow(
      id: "memoir.close.background-foreground", title: "A period due while Memoir is in the background closes on the next foreground", app: "Memoir",
      checklist: ["15.4"], tags: Self.gameTags, launch: try CloseLaunch.periodDue(at: "2026-06-03T21:59:10Z", clock: .running),
      steps: [
        Step("Open Memoir fifty seconds before May may close", expected: "Nothing is closed yet.") { context in
          started.instant = Date()
          try CloseScreen(context).waitForToday()
        } assertions: { context in
          try CloseScreen(context).expectStaysAbsent(CloseRecord.homeClose("2026-05-01"), because: "May may close only from June 4", for: 3)
        },
        Step(
          "Keep Memoir in the background past midnight, then bring it to the front",
          expected: "Today still shows June 3 when Memoir leaves; back in front it shows June 4 and May closes.",
          audit: .skip
        ) { context in
          let screen = CloseScreen(context)
          guard Date().timeIntervalSince(started.instant) < CloseLaunch.backgroundDeadline else {
            throw FlowExpectationFailure("Memoir took too long to open: midnight would pass in the foreground")
          }
          try screen.expectStaysAbsent(CloseRecord.homeClose("2026-05-01"), because: "midnight has not passed yet", for: 1)
          try screen.expectLabel(TodayAccessibilityID.screenDayName, contains: ["Wednesday, June 3"], timeout: 2)
          context.sendToBackground()
          screen.pause(until: started.instant.addingTimeInterval(CloseLaunch.pastMidnight))
          #if os(iOS)
            guard context.app.state != .runningForeground else { throw FlowExpectationFailure("Memoir is still in the foreground") }
          #endif
          context.bringToForeground()
          try screen.waitForToday()
        } assertions: { context in
          let screen = CloseScreen(context)
          try screen.expectLabel(TodayAccessibilityID.screenDayName, contains: ["Thursday, June 4"])
          try screen.expectLabel(CloseRecord.homeClose("2026-05-01"), contains: CloseRecord.mayReward)
        },
      ]
    ).run(in: self)
  }

  @MainActor
  func testShouldCloseAnUnloggedMonthAsUnscored() throws {
    try Flow(
      id: "memoir.close.unscored-month", title: "A month with too little logging closes unscored with the worst penalty and no deposit", app: "Memoir",
      checklist: ["15.5"], tags: Self.gameTags, launch: try CloseLaunch.periodDue(at: "2026-07-05T10:00:00Z"),
      steps: [
        Step("Open Memoir after a June logged on three days", expected: "June closes unscored: the worst fine as far as coins allow, XP −40% for 30 days and no deposit.") {
          context in
          try CloseScreen(context).waitForToday()
        } assertions: { context in
          let screen = CloseScreen(context)
          try screen.expectLabel(CloseRecord.homeClose("2026-05-01"), contains: [CloseRecord.mayDeposit])
          let june = try screen.expectLabel(CloseRecord.homeClose("2026-06-01"), contains: ["40%"], excludes: ["€"])
          try screen.expectDebuff(in: june, lasting: 30)
        },
        Step("Read the hero's coins", expected: "Coins never go below zero; the debuff shows on Hero.") { context in
          try CloseScreen(context).expectNumber(in: TodayAccessibilityID.heroCardCoins, equals: 0)
          try CloseScreen(context).openHero()
        } assertions: { context in
          let screen = CloseScreen(context)
          try screen.expectNumber(in: HeroAccessibilityID.crestCoins, equals: 0)
          try screen.expectLabel(HeroAccessibilityID.overviewDebuff, contains: ["40%"])
        },
        Step("Look for a June deposit", expected: "Savings list May's deposit and nothing for June.") { context in
          try CloseScreen(context).openMoney()
        } assertions: { context in
          let screen = CloseScreen(context)
          try screen.expectLabel(MoneyAccessibilityID.savingsMonth("2026-05-01"), contains: [CloseRecord.mayDeposit])
          try screen.expectNoDeposit(in: "2026-06-01")
        },
      ]
    ).run(in: self)
  }

  @MainActor
  func testShouldHoldACloseForAPendingRateUpToSevenDays() throws {
    try Flow(
      id: "memoir.close.rate-pending", title: "A close waits up to seven days for a missing rate, then closes without that expense", app: "Memoir",
      checklist: ["15.7"], tags: Self.tags, launch: try CloseLaunch.periodDue(at: "2026-06-03T21:40:00Z", vault: .disk), devices: [.phone],
      steps: [
        Step("Add a kroner expense on May 31 before May may close", expected: "The expense waits for a rate, which a UI test never fetches.") { context in
          let screen = CloseScreen(context)
          try screen.waitForToday()
          try screen.addExpense(amount: "10000", currency: "DKK", on: (month: "May 2026", day: "May 31"))
        } assertions: { context in
          let screen = CloseScreen(context)
          try screen.tapSegment("Year", of: MoneyAccessibilityID.overviewRange)
          try screen.press(MoneyAccessibilityID.overviewSpentHomeToggle)
          try screen.expectPresent(MoneyAccessibilityID.overviewPendingNote)
        },
        Step("Open Memoir on the day May may close", expected: "The close waits for the rate.") { context in
          try CloseScreen(context).relaunch(at: "2026-06-04T08:00:00Z")
        } assertions: { context in
          try CloseScreen(context).expectStaysAbsent(CloseRecord.homeClose("2026-05-01"), because: "an expense of May waits for a rate")
        },
        Step("Open it on the seventh day", expected: "The close still waits.") { context in
          try CloseScreen(context).relaunch(at: "2026-06-10T20:00:00Z")
        } assertions: { context in
          try CloseScreen(context).expectStaysAbsent(CloseRecord.homeClose("2026-05-01"), because: "the hold lasts seven days")
        },
        Step("Open it once the hold has ended", expected: "May closes without the expense waiting for a rate: within its typical month, not over its limit.") { context in
          try CloseScreen(context).relaunch(at: "2026-06-11T08:00:00Z")
        } assertions: { context in
          try CloseScreen(context).expectLabel(CloseRecord.homeClose("2026-05-01"), contains: CloseRecord.mayReward)
        },
      ]
    ).run(in: self)
  }

  @MainActor
  func testShouldKeepAClosedMonthWhenARefundComesLater() throws {
    let before = CloseMemo()
    let refunded = CloseRecord.expense("period-due", "home-2026-05-26")
    try Flow(
      id: "memoir.close.refund-after-close", title: "A refund entered after its month closed changes neither the score nor the deposit", app: "Memoir",
      checklist: ["15.8"], tags: Self.tags, launch: try CloseLaunch.periodDue(at: "2026-06-07T10:00:00Z"),
      steps: [
        Step("Let May close", expected: "May closes within its typical month with its deposit.") { context in
          try CloseScreen(context).waitForToday()
        } assertions: { context in
          let screen = CloseScreen(context)
          before.text = try screen.expectLabel(CloseRecord.homeClose("2026-05-01"), contains: CloseRecord.mayReward + [CloseRecord.mayDeposit])
          try screen.expectNumber(in: TodayAccessibilityID.heroCardCoins, equals: CloseRecord.coinsAfterMay)
        },
        Step("Refund a May expense", expected: "The refund is saved on the closed month's expense.") { context in
          let screen = CloseScreen(context)
          try screen.openMoney()
          try screen.tapSegment("Year", of: MoneyAccessibilityID.overviewRange)
          try screen.press(MoneyAccessibilityID.expenseRow(refunded))
          try screen.press(MoneyAccessibilityID.expenseRefund)
          try screen.press(MoneyAccessibilityID.refundSave)
        } assertions: { context in
          try CloseScreen(context).expectPresent(MoneyAccessibilityID.expenseRefundedBadgeFull)
        },
        Step("Read the closed month again", expected: "May's score and deposit do not change.") { context in
          try CloseScreen(context).openToday()
        } assertions: { context in
          let screen = CloseScreen(context)
          try screen.expectLabel(CloseRecord.homeClose("2026-05-01"), equals: before.text)
          try screen.expectNumber(in: TodayAccessibilityID.heroCardCoins, equals: CloseRecord.coinsAfterMay)
          try screen.openMoney()
          try screen.expectLabel(MoneyAccessibilityID.savingsMonth("2026-05-01"), contains: [CloseRecord.mayDeposit])
        },
      ]
    ).run(in: self)
  }

  @MainActor
  func testShouldCloseEachDuePeriodOnceAndInOrderAfterAQuit() throws {
    try Flow(
      id: "memoir.close.interrupted-run", title: "After quitting right after launch with two periods due, each closes once and in order", app: "Memoir", checklist: ["15.11"],
      tags: Self.gameTags, launch: try CloseLaunch.periodDue(at: "2026-07-05T10:00:00Z", vault: .disk),
      steps: [
        Step(
          "Quit right after launch, then open Memoir again",
          expected: "May and June are each listed once, and coins are 0: May closed before June, whose fine took May's reward."
        ) { context in
          context.app.terminate()
          try CloseScreen(context).relaunch()
        } assertions: { context in
          try CloseScreen(context).expectMayThenJuneClosed()
        },
        Step("Open it once more", expected: "Each close is still listed once, coins are still 0 and the savings are unchanged.") { context in
          try CloseScreen(context).relaunch()
        } assertions: { context in
          let screen = CloseScreen(context)
          try screen.expectMayThenJuneClosed()
          try screen.openMoney()
          try screen.expectLabel(MoneyAccessibilityID.savingsMonth("2026-05-01"), contains: [CloseRecord.mayDeposit])
          try screen.expectNoDeposit(in: "2026-06-01")
        },
      ]
    ).run(in: self)
  }
}

nonisolated final class MemoirStreakFlows: MemoirCloseFlowCase {
  @MainActor
  func testShouldOfferNoSpendOnlyInsideTheLateWindow() throws {
    try Flow(
      id: "memoir.close.no-spend-window", title: "No spend for the open day and the late window, refused for older days", app: "Memoir", checklist: ["15.1"],
      tags: Self.gameTags, launch: try CloseLaunch.periodDue(at: "2026-06-07T10:00:00Z"),
      steps: [
        Step("Open Today with three days unlogged", expected: "No spend is offered for today and the two days before, and refused for the day before those.") { context in
          try CloseScreen(context).waitForToday()
        } assertions: { context in
          let screen = CloseScreen(context)
          try screen.reveal(MoneyAccessibilityID.gameNoSpend)
          try screen.reveal(MoneyAccessibilityID.gameNoSpendDay("2026-06-06"))
          try screen.reveal(MoneyAccessibilityID.gameNoSpendDay("2026-06-05"))
          try screen.expectStaysAbsent(MoneyAccessibilityID.gameNoSpendDay("2026-06-04"), because: "June 4 is older than the late window")
        },
        Step("Log no spend for today", expected: "Today reads as covered and is no longer offered.") { context in
          try CloseScreen(context).logNoSpend(today: true, back: [])
        } assertions: { context in
          try CloseScreen(context).reveal(MoneyAccessibilityID.gameNoSpendDay("2026-06-06"))
        },
        Step("Log the two days before", expected: "Each day is logged once and leaves the offer; nothing older is offered.") { context in
          try CloseScreen(context).logNoSpend(today: false, back: ["2026-06-06", "2026-06-05"])
        } assertions: { context in
          try CloseScreen(context).expectNoIdentifier(withPrefix: MoneyAccessibilityID.gameNoSpendDay(""), because: "every day the window takes is covered")
        },
        Step("Read the week on Money", expected: "Today reads as covered and the week counts each logged day once.") { context in
          try CloseScreen(context).openMoney()
        } assertions: { context in
          let screen = CloseScreen(context)
          try screen.expectPresent(MoneyAccessibilityID.gameCovered)
          try screen.expectNumber(in: MoneyAccessibilityID.gameWeek, equals: 6)
          try screen.expectNoIdentifier(withPrefix: MoneyAccessibilityID.gameNoSpendDay(""), because: "no day of the window is left to log")
        },
      ]
    ).run(in: self)
  }

  @MainActor
  func testShouldGrowAndResetTheMoneyStreakAsWeeksSettle() throws {
    let streak = CloseMemo()
    try Flow(
      id: "memoir.close.money-streak", title: "The money streak grows with a settled week of five logged days and resets after a thin or empty week", app: "Memoir",
      checklist: ["15.2"], tags: Self.gameTags, launch: try CloseLaunch.periodDue(at: "2026-06-07T10:00:00Z", vault: .disk),
      steps: [
        Step("Log the rest of a week", expected: "The week of June 1 has six logged days; the streak has not moved yet.") { context in
          let screen = CloseScreen(context)
          try screen.waitForToday()
          try screen.openMoney()
          streak.number = try screen.number(in: MoneyAccessibilityID.gameStreak)
          try screen.openToday()
          try screen.logNoSpend(today: true, back: ["2026-06-06", "2026-06-05"])
          try screen.openMoney()
        } assertions: { context in
          let screen = CloseScreen(context)
          try screen.expectNumber(in: MoneyAccessibilityID.gameWeek, equals: 6)
          try screen.expectNumber(in: MoneyAccessibilityID.gameStreak, equals: streak.number)
        },
        Step("Let the week settle", expected: "Two days after the week the money streak has grown by one.") { context in
          let screen = CloseScreen(context)
          try screen.relaunch(at: "2026-06-10T10:00:00Z")
          try screen.openMoney()
        } assertions: { context in
          try CloseScreen(context).expectNumber(in: MoneyAccessibilityID.gameStreak, equals: streak.number + 1)
        },
        Step("Log one day of the next week", expected: "The week of June 8 gets a single logged day.") { context in
          let screen = CloseScreen(context)
          try screen.openToday()
          try screen.logNoSpend(today: true, back: [])
          try screen.openMoney()
        } assertions: { context in
          try CloseScreen(context).expectNumber(in: MoneyAccessibilityID.gameWeek, equals: 1)
        },
        Step("Let the thin week settle", expected: "A week with fewer than five logged days resets the streak.") { context in
          let screen = CloseScreen(context)
          try screen.relaunch(at: "2026-06-17T10:00:00Z")
          try screen.openMoney()
        } assertions: { context in
          try CloseScreen(context).expectNumber(in: MoneyAccessibilityID.gameStreak, equals: 0)
        },
        Step("Log five days of the week of June 15", expected: "The week of June 15 gets five logged days.") { context in
          let screen = CloseScreen(context)
          try screen.openToday()
          try screen.logNoSpend(today: true, back: ["2026-06-16", "2026-06-15"])
          try screen.relaunch(at: "2026-06-19T10:00:00Z")
          try screen.logNoSpend(today: true, back: ["2026-06-18"])
          try screen.openMoney()
        } assertions: { context in
          try CloseScreen(context).expectNumber(in: MoneyAccessibilityID.gameWeek, equals: 5)
        },
        Step("Let it settle", expected: "The streak grows to one.") { context in
          let screen = CloseScreen(context)
          try screen.relaunch(at: "2026-06-24T10:00:00Z")
          try screen.openMoney()
        } assertions: { context in
          try CloseScreen(context).expectNumber(in: MoneyAccessibilityID.gameStreak, equals: 1)
        },
        Step("Let a week pass with nothing logged", expected: "A gap week resets the streak.") { context in
          let screen = CloseScreen(context)
          try screen.relaunch(at: "2026-07-01T10:00:00Z")
          try screen.openMoney()
        } assertions: { context in
          try CloseScreen(context).expectNumber(in: MoneyAccessibilityID.gameStreak, equals: 0)
        },
      ]
    ).run(in: self)
  }

  @MainActor
  func testShouldHideMomentumWithoutQuestsAndCountMoneyAsActivity() throws {
    try Flow(
      id: "memoir.close.quests-off-momentum", title: "Without an active quest momentum hides, and money activity keeps the hero from returning", app: "Memoir",
      checklist: ["15.9"], tags: Self.gameTags, launch: try CloseLaunch.dayTurn(vault: .disk),
      steps: [
        Step("Open Today and Hero with quests kept all week", expected: "Momentum shows on Today and on Hero.") { context in
          try CloseScreen(context).waitForToday()
        } assertions: { context in
          let screen = CloseScreen(context)
          try screen.expectPresent(TodayAccessibilityID.heroCardMomentum)
          try screen.openHero()
          try screen.expectPresent(HeroAccessibilityID.overviewMomentum)
        },
        Step("Turn Quests off", expected: "Momentum is not shown without an active quest: Hero hides it, and Today goes with Quests.") { context in
          let screen = CloseScreen(context)
          try screen.setQuests(on: false)
          try screen.openHero()
        } assertions: { context in
          let screen = CloseScreen(context)
          try screen.expectStaysAbsent(HeroAccessibilityID.overviewMomentum, because: "no quest is active")
          try screen.expectTabAbsent("today", because: "Today shows only with Quests")
        },
        Step("Log money over the next nine days", expected: "Only money is logged, every third day, nine days after the last kept quest.") { context in
          let screen = CloseScreen(context)
          for day in ["2026-06-18T10:00:00Z", "2026-06-21T10:00:00Z", "2026-06-24T10:00:00Z"] {
            try screen.relaunch(at: day, waitingFor: nil)
            try screen.openMoney()
            try screen.logNoSpend(today: true, back: [])
          }
        },
        Step(
          "Turn Quests back on and open Today", expected: "Money activity kept the hero active: Today does not greet a returner, and Hero offers no coming back.",
          coverageExemptions: [.label("Today"), .label("Plan")]
        ) { context in
          let screen = CloseScreen(context)
          try screen.setQuests(on: true)
          switch context.device.kind {
          case .phone: try context.openReAddedTab("today", showing: TodayAccessibilityID.screenDayName)
          case .pad, .mac: try screen.openToday()
          }
        } assertions: { context in
          let screen = CloseScreen(context)
          try screen.expectPresent(TodayAccessibilityID.heroCardCard)
          try screen.expectStaysAbsent(TodayAccessibilityID.comingBackCard("returner"), because: "money activity on June 24 keeps the hero active")
          try screen.openHero()
          try screen.expectStaysAbsent(HeroAccessibilityID.screenComingBackLink, because: "the hero is not coming back", for: 2)
        },
      ]
    ).run(in: self)
  }
}

nonisolated final class MemoirFineFlows: MemoirCloseFlowCase {
  @MainActor
  func testShouldFineEachOverspentMonthWithItsDebuff() throws {
    let coins = CloseMemo()
    try Flow(
      id: "memoir.close.overspending", title: "Overspending by 5, 20 and 30 percent closes over by at most 10, 25 and more percent", app: "Memoir",
      checklist: ["15.6"], tags: Self.gameTags, launch: try CloseLaunch.periodDue(at: "2026-06-06T10:00:00Z", vault: .disk),
      steps: [
        Step("Overspend June by 5% and log most of its days", expected: "June spends 105% of Home's limit and is logged on 21 of its days.") { context in
          let screen = CloseScreen(context)
          try screen.waitForToday()
          try screen.expectLabel(CloseRecord.homeClose("2026-05-01"), contains: CloseRecord.mayReward)
          try screen.press(MoneyAccessibilityID.gameGotIt)
          try screen.addExpense(amount: "1385")
          try screen.openToday()
          try screen.logMonth(from: 6, through: 21, of: "2026-06", today: false)
          try screen.expectNumber(in: TodayAccessibilityID.heroCardCoins, equals: CloseRecord.coinsAfterMay)
          coins.number = CloseRecord.coinsAfterMay
        },
        Step("Let June close", expected: "June closes over by at most 10%: a fine of 15 coins and XP −15% for 7 days, shown on Hero.") { context in
          try CloseScreen(context).relaunch(at: "2026-07-06T10:00:00Z")
        } assertions: { context in
          try CloseScreen(context).expectOverspentClose("2026-06-01", fine: 15, penalty: "15%", days: 7, coins: coins)
        },
        Step("Overspend July by 20% and log most of its days", expected: "July spends 120% of Home's limit and is logged on 21 of its days.") { context in
          let screen = CloseScreen(context)
          try screen.openToday()
          try screen.press(MoneyAccessibilityID.gameGotIt)
          try screen.addExpense(amount: "1800")
          try screen.openToday()
          try screen.logMonth(from: 6, through: 24, of: "2026-07", today: false)
        },
        Step("Let July close", expected: "July closes over by at most 25%: a fine of 30 coins as far as coins allow and XP −25% for 14 days, shown on Hero.") { context in
          try CloseScreen(context).relaunch(at: "2026-08-06T10:00:00Z")
        } assertions: { context in
          try CloseScreen(context).expectOverspentClose("2026-07-01", fine: 30, penalty: "25%", days: 14, coins: coins)
        },
        Step("Overspend August by 30% and log most of its days", expected: "August spends 130% of Home's limit and is logged on 21 of its days.") { context in
          let screen = CloseScreen(context)
          try screen.openToday()
          try screen.press(MoneyAccessibilityID.gameGotIt)
          try screen.addExpense(amount: "1950")
          try screen.openToday()
          try screen.logMonth(from: 6, through: 24, of: "2026-08", today: false)
        },
        Step("Let August close", expected: "August closes over by more than 25%: a fine of 60 coins as far as coins allow and XP −40% for 30 days, shown on Hero.") {
          context in
          try CloseScreen(context).relaunch(at: "2026-09-06T10:00:00Z")
        } assertions: { context in
          try CloseScreen(context).expectOverspentClose("2026-08-01", fine: 60, penalty: "40%", days: 30, coins: coins)
        },
      ]
    ).run(in: self)
  }
}

@MainActor
private final class CloseMemo {
  var number = 0
  var text = ""
  var instant = Date.distantPast
}

private enum CloseLaunch {
  /// The flow's first step must hand Memoir to the background before the scenario's running clock reaches midnight, fifty seconds after launch.
  static let backgroundDeadline: TimeInterval = 35
  static let pastMidnight: TimeInterval = 65
  /// `MemoirUITestScenario.timeZoneIdentifier`, so the device's calendar and date pickers count days as the account does.
  static let scenarioZone = TimeZone(identifier: "Europe/Berlin")

  static func periodDue(at instant: String? = nil, vault: UITestLaunchOptions.Vault = .memory, clock: UITestLaunchOptions.ClockMode = .frozen) throws
    -> UITestLaunch
  {
    UITestLaunch(scenario: "period-due", clock: try fixed(instant, clock), timeZone: scenarioZone, vault: vault)
  }

  /// Held at the scenario's instant, so the hero's day does not turn under the flow.
  static func dayTurn(vault: UITestLaunchOptions.Vault) throws -> UITestLaunch {
    UITestLaunch(scenario: "day-turn", clock: try fixed("2026-06-15T21:59:50Z", .frozen), timeZone: scenarioZone, vault: vault)
  }

  static func fixed(_ instant: String?, _ mode: UITestLaunchOptions.ClockMode) throws -> UITestLaunchOptions.Clock {
    guard let instant else { return .system }
    return .fixed(try Date(instant, strategy: .iso8601), mode)
  }
}

/// The period-due scenario's facts, which the UI-test target cannot read from MemoirCore.
private enum CloseRecord {
  /// `BudgetRecord.homeID` and `MemoirUITestScenario.recordID`, derived as MemoirCore derives them.
  static let home = derivedID("com.shadow.library.memoircore.home-budget", "home")

  /// May spent €940.00 against a typical month of €1,010.00: within it, so 40 XP and 8 coins, and 110% of the typical month less the spending saved.
  static let mayReward = ["+40 XP", "+8 coins"]
  static let mayDeposit = "€171.00"
  /// February to April closed within their limits before a typical month existed, 3 coins each; May adds 8.
  static let coinsAfterMay = 17

  static func expense(_ scenario: String, _ key: String) -> UUID {
    derivedID("com.shadow.library.memoircore.uitest.expense", "\(scenario).\(key)")
  }

  static func homeClose(_ periodStart: String) -> String {
    MoneyAccessibilityID.gameClose(budget: home, periodStart: periodStart)
  }
}

@MainActor
private struct CloseScreen {
  static let absenceWindow: TimeInterval = 8
  static let launchTimeout: TimeInterval = 90

  let context: FlowContext
  private let file: StaticString
  private let line: UInt

  /// Failures name the step line that made the screen, which is where a flow reads them.
  init(_ context: FlowContext, file: StaticString = #filePath, line: UInt = #line) {
    self.context = context
    self.file = file
    self.line = line
  }

  private func failure(_ message: String) -> FlowExpectationFailure {
    FlowExpectationFailure(message, file: file, line: line)
  }

  private var app: XCUIApplication { context.app }

  func waitForToday() throws {
    try context.waitFor(TodayAccessibilityID.heroCardCard, timeout: Self.launchTimeout)
  }

  /// A frozen clock starts again at its instant on every launch, so time passes only by launching at a later one.
  /// Nil waits for no screen, for a vault whose first tab has no fixed screen to wait for.
  func relaunch(at instant: String? = nil, waitingFor anchor: String? = TodayAccessibilityID.heroCardCard) throws {
    var next = context.launch
    if let instant { next.clock = try CloseLaunch.fixed(instant, .frozen) }
    try context.relaunch(with: next)
    if let anchor { try context.waitFor(anchor, timeout: Self.launchTimeout) }
  }

  func openToday() throws {
    try open("today", until: TodayAccessibilityID.heroCardCard)
  }

  func openMoney() throws {
    try open("money", until: MoneyAccessibilityID.overviewAddExpense)
  }

  func openHero() throws {
    try open("hero", until: HeroAccessibilityID.crestCoins)
  }

  /// A tab already chosen pops to its root on a second tap, which the first may not have done.
  private func open(_ destination: String, until anchor: String) throws {
    let target = context.device.choose(phone: NavigationAccessibilityID.tab(destination), mac: NavigationAccessibilityID.sidebarRow(destination))
    try context.closeSettingsWindow()
    try context.tap(target)
    if !context.element(anchor).waitForExistence(timeout: 3) { try context.tap(target) }
    try context.waitFor(anchor)
  }

  /// Gone by its identifier and by its en_US title, so a tab that lost its identifier cannot pass for an absent one.
  func expectTabAbsent(_ key: String, because reason: String) throws {
    guard context.device.kind == .phone else { return try expectStaysAbsent(NavigationAccessibilityID.sidebarRow(key), because: reason, for: 1) }
    try expectStaysAbsent(NavigationAccessibilityID.tab(key), because: reason, for: 1)
    guard let title = FlowContext.tabTitles[key], !app.tabBars.buttons[title].exists else {
      throw failure("The \(key) tab is shown or has no known title, though \(reason)")
    }
  }

  /// Turning Quests off asks to pause the active quests first; turning it on asks nothing.
  func setQuests(on: Bool) throws {
    try openSettings()
    try press(SettingsAccessibilityID.rootFeatures)
    let toggle = SettingsAccessibilityID.featuresToggle("quests")
    try context.reveal(toggle)
    try context.toggle(toggle)
    if !on { try press(SettingsAccessibilityID.featuresPauseConfirm) }
    let value = on ? "1" : "0"
    try waitUntil("Quests to read \(value)", timeout: FlowContext.defaultTimeout) { context.element(toggle).textValue == value }
  }

  /// On the phone Settings sits in every tab root's toolbar, so a tab showing a pushed screen is passed over.
  private func openSettings() throws {
    guard context.device.kind == .phone else { return try context.openSidebarRow("settings") }
    let link = NavigationAccessibilityID.toolbarLink("settings")
    for tab in ["today", "plan", "money", "reflect", "hero"] where context.element(NavigationAccessibilityID.tab(tab)).exists {
      try context.tap(NavigationAccessibilityID.tab(tab))
      if context.element(link).waitForExistence(timeout: 2) { return try press(link) }
    }
    throw failure("No tab offers Settings")
  }

  func logNoSpend(today: Bool, back days: [String]) throws {
    if today { try logNoSpend(MoneyAccessibilityID.gameNoSpend) }
    for day in days { try logNoSpend(MoneyAccessibilityID.gameNoSpendDay(day)) }
  }

  private func logNoSpend(_ identifier: String) throws {
    try press(identifier)
    try context.waitForAbsence(identifier)
  }

  /// Logs every day from `first` through `last` of `month` ("2026-06"), launching every third day, since a day takes logging only on it or the two after.
  func logMonth(from first: Int, through last: Int, of month: String, today logsFirstDay: Bool) throws {
    var day = first
    var logsToday = logsFirstDay
    while true {
      let back = (1...2).map { day - $0 }.filter { $0 >= first - 2 && $0 >= 1 }.map { Self.date(month, $0) }
      try logNoSpend(today: logsToday, back: back.filter(isOffered))
      day += 3
      guard day <= last else { return }
      try relaunch(at: "\(Self.date(month, day))T10:00:00Z")
      logsToday = true
    }
  }

  private func isOffered(_ day: String) -> Bool {
    context.element(MoneyAccessibilityID.gameNoSpendDay(day)).waitForExistence(timeout: 2)
  }

  func addExpense(amount: String, currency: String? = nil, on date: (month: String, day: String)? = nil) throws {
    try openMoney()
    try press(MoneyAccessibilityID.overviewAddExpense)
    try reveal(MoneyAccessibilityID.expenseFormAmount)
    try context.type(amount, into: MoneyAccessibilityID.expenseFormAmount)
    if let currency { try choose(currency, in: MoneyAccessibilityID.expenseFormCurrency) }
    if let date {
      try openCalendar(MoneyAccessibilityID.expenseFormDate, showing: date.month)
      try chooseDay(date.day)
      try closeCalendar()
    }
    try press(MoneyAccessibilityID.expenseFormSave)
    try context.waitFor(MoneyAccessibilityID.overviewAddExpense)
  }

  func expectOverspentClose(_ periodStart: String, fine: Int, penalty: String, days: Int, coins: CloseMemo) throws {
    let applied = min(fine, coins.number)
    let expected = [penalty] + (applied > 0 ? ["−\(applied) coins"] : [])
    let close = try expectLabel(CloseRecord.homeClose(periodStart), contains: expected, excludes: ["€"])
    try expectDebuff(in: close, lasting: days)
    try expectNumber(in: TodayAccessibilityID.heroCardCoins, equals: coins.number - applied)
    coins.number -= applied
    try openHero()
    let badge = try expectLabel(HeroAccessibilityID.overviewDebuff, contains: [penalty])
    guard Self.day(after: "until", in: badge) == Self.day(after: "until", in: close) else {
      throw failure("Hero's debuff reads “\(badge)”, which ends on another day than the close's “\(close)”")
    }
  }

  /// The debuff starts on the day of the close and lasts `days` days, its last one included.
  func expectDebuff(in close: String, lasting days: Int) throws {
    guard let closed = Self.day(after: "closed", in: close), let until = Self.day(after: "until", in: close) else {
      throw failure("The close reads “\(close)”, with no close day or no debuff end")
    }
    guard until - closed + 1 == days else { throw failure("The close reads “\(close)”: its debuff lasts \(until - closed + 1) days, not \(days)") }
  }

  func expectMayThenJuneClosed() throws {
    try expectLabel(CloseRecord.homeClose("2026-05-01"), contains: CloseRecord.mayReward + [CloseRecord.mayDeposit])
    try expectLabel(CloseRecord.homeClose("2026-06-01"), contains: ["40%"], excludes: ["€"])
    for month in ["2026-05-01", "2026-06-01"] {
      let rows = app.descendants(matching: .any).matching(identifier: CloseRecord.homeClose(month)).count
      guard rows == 1 else { throw failure("Today shows \(rows) closes of Home's month from \(month), not 1") }
    }
    try expectNumber(in: TodayAccessibilityID.heroCardCoins, equals: 0)
  }

  func expectNoDeposit(in month: String) throws {
    let row = context.element(MoneyAccessibilityID.savingsMonth(month))
    guard row.exists || (try? reveal(MoneyAccessibilityID.savingsMonth(month))) != nil else { return }
    let label = Self.plain(row.displayedText)
    guard !label.contains("€") else { throw failure("Savings show a deposit for \(month): “\(label)”") }
  }

  @discardableResult
  func expectLabel(_ identifier: String, contains needles: [String], excludes: [String] = [], timeout: TimeInterval = FlowContext.defaultTimeout) throws -> String {
    try readable(identifier, timeout: timeout)
    var label = ""
    let matches = {
      label = Self.plain(context.element(identifier).displayedText)
      return needles.allSatisfy(label.contains) && !excludes.contains(where: label.contains)
    }
    do {
      try waitUntil("\(identifier) to read \(needles) and none of \(excludes)", timeout: timeout, matches)
    } catch {
      throw failure("\(identifier) reads “\(label)”, not \(needles) without \(excludes)")
    }
    return label
  }

  func expectLabel(_ identifier: String, equals expected: String) throws {
    let label = Self.plain(try readable(identifier).displayedText)
    guard label == expected else { throw failure("\(identifier) reads “\(label)”, not “\(expected)” as before") }
  }

  func number(in identifier: String) throws -> Int {
    let label = Self.plain(try readable(identifier).displayedText)
    guard let match = label.firstMatch(of: /\d[\d,]*/), let number = Int(match.output.replacingOccurrences(of: ",", with: "")) else {
      throw failure("\(identifier) reads “\(label)”, with no number")
    }
    return number
  }

  func expectNumber(in identifier: String, equals expected: Int) throws {
    var read: Int?
    do {
      try waitUntil("\(identifier) to read \(expected)", timeout: FlowContext.defaultTimeout) {
        read = try? number(in: identifier)
        return read == expected
      }
    } catch {
      throw failure("\(identifier) reads \(read.map(String.init) ?? "no number"), not \(expected)")
    }
  }

  /// Watches the whole window rather than waiting for the element to go, since what is checked is that it never comes.
  func expectStaysAbsent(_ identifier: String, because reason: String, for window: TimeInterval = absenceWindow) throws {
    let deadline = Date().addingTimeInterval(window)
    repeat {
      if context.element(identifier).exists { throw failure("\(identifier) is on screen, though \(reason)") }
      RunLoop.current.run(until: Date().addingTimeInterval(0.25))
    } while Date() < deadline
  }

  func expectNoIdentifier(withPrefix prefix: String, because reason: String) throws {
    let found = identifiers(withPrefix: prefix)
    guard found.isEmpty else { throw failure("\(found) are on screen, though \(reason)") }
  }

  private func identifiers(withPrefix prefix: String) -> [String] {
    app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH %@", prefix)).allElementsBoundByIndex.map(\.identifier)
  }

  func pause(until instant: Date) {
    while Date() < instant { RunLoop.current.run(until: min(instant, Date().addingTimeInterval(1))) }
  }

  func press(_ identifier: String) throws {
    try reveal(identifier)
    try context.tap(identifier)
  }

  /// A bar item is in reach where it is; anything else is scrolled into the part of the window no bar covers.
  @discardableResult
  func reveal(_ identifier: String, timeout: TimeInterval = FlowContext.defaultTimeout) throws -> XCUIElement {
    let target = context.element(identifier)
    if target.waitForExistence(timeout: min(timeout, 5)), target.isHittable, isOnABar(CGPoint(x: target.frame.midX, y: target.frame.midY)) { return target }
    return try context.reveal(identifier, timeout: timeout)
  }

  func expectPresent(_ identifier: String) throws {
    try readable(identifier)
  }

  /// A label is read wherever the element is, so only an element not made yet is scrolled for; text and images are never hittable.
  @discardableResult
  private func readable(_ identifier: String, timeout: TimeInterval = FlowContext.defaultTimeout) throws -> XCUIElement {
    let target = context.element(identifier)
    if !target.waitForExistence(timeout: min(timeout, 5)) { _ = try? context.reveal(identifier, timeout: timeout) }
    guard target.exists else { throw failure("“\(identifier)” never came on screen") }
    return target
  }

  /// A segment takes the control's identifier, so it is found by its title inside the control: a button on the phone, a radio button on the Mac.
  func tapSegment(_ title: String, of identifier: String) throws {
    let control = try reveal(identifier)
    #if os(macOS)
      let segment = control.radioButtons[title]
    #else
      let segment = control.buttons[title]
    #endif
    guard segment.waitForExistence(timeout: FlowContext.defaultTimeout) else { throw failure("“\(title)” is not a segment of \(identifier)") }
    segment.tapOrClick()
  }

  /// A button labelled `option` on the phone, an item of the picker's own menu titled so on the Mac.
  private func choose(_ option: String, in picker: String) throws {
    try press(picker)
    let item = context.device.choose(
      phone: app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@ AND NOT (identifier == %@)", option, picker)),
      mac: context.element(picker).menuItems.matching(NSPredicate(format: "title BEGINSWITH %@", option))
    ).firstMatch
    guard item.waitForExistence(timeout: FlowContext.defaultTimeout) else { throw failure("\(picker) offers no option “\(option)”") }
    item.tapOrClick()
  }

  /// A compact date picker opens its calendar from the button inside it; the calendar then steps back to `month` ("May 2026").
  private func openCalendar(_ identifier: String, showing month: String) throws {
    let picker = try reveal(identifier)
    let button = picker.buttons.firstMatch
    (button.exists ? button : picker).tapOrClick()
    let shown = app.buttons.matching(identifier: "DatePicker.Show").firstMatch
    guard shown.waitForExistence(timeout: FlowContext.defaultTimeout) else { throw failure("\(identifier) opened no calendar") }
    for _ in 0..<12 {
      if (shown.value as? String) == month { return }
      app.buttons.matching(identifier: "DatePicker.PreviousMonth").firstMatch.tapOrClick()
    }
    throw failure("The calendar never showed \(month)")
  }

  private func chooseDay(_ text: String) throws {
    let day = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", text)).firstMatch
    guard day.waitForExistence(timeout: 5), day.isEnabled else { throw failure("The calendar offers no day “\(text)”") }
    day.tapOrClick()
  }

  private func closeCalendar() throws {
    let dismiss = app.buttons.matching(identifier: "PopoverDismissRegion").firstMatch
    guard dismiss.waitForExistence(timeout: 5) else { throw failure("No calendar is open") }
    dismiss.tapOrClick()
  }

  private func waitUntil(_ description: String, timeout: TimeInterval, _ condition: () throws -> Bool) throws {
    let deadline = Date().addingTimeInterval(timeout)
    while Date() < deadline {
      if try condition() { return }
      RunLoop.current.run(until: Date().addingTimeInterval(0.25))
    }
    guard try condition() else { throw failure("Timed out after \(Int(timeout)) s waiting for \(description)") }
  }

  private func isOnABar(_ point: CGPoint) -> Bool {
    #if os(iOS)
      [app.navigationBars.firstMatch, app.tabBars.firstMatch].contains { $0.exists && $0.frame.contains(point) }
    #else
      false
    #endif
  }

  static func plain(_ text: String) -> String {
    text.replacingOccurrences(of: "\u{00A0}", with: " ").replacingOccurrences(of: "\u{202F}", with: " ")
  }

  static func date(_ month: String, _ day: Int) -> String {
    "\(month)-\(day < 10 ? "0" : "")\(day)"
  }

  private static let months = ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"]

  /// The day of 2026 an en_US label names after `word` ("closed Jul 6", "until Jul 12"), counted from January 1.
  static func day(after word: String, in label: String) -> Int? {
    guard let range = label.range(of: "\(word) ") else { return nil }
    let words = label[range.upperBound...].split(separator: " ", maxSplits: 2)
    guard words.count >= 2, let month = months.firstIndex(of: String(words[0].prefix(3))),
      let day = Int(words[1].prefix { $0.isNumber }),
      let date = Calendar(identifier: .gregorian).date(from: DateComponents(timeZone: .gmt, year: 2026, month: month + 1, day: day))
    else { return nil }
    return Int(date.timeIntervalSince1970 / 86_400)
  }
}
