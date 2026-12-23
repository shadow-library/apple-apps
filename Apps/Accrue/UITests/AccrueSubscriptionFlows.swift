import Foundation
import ShadowUITesting
import XCTest

nonisolated final class AccrueSubscriptionFlows: XCTestCase {
  @MainActor
  func testShouldConfirmADueChargeFromOverview() throws {
    let music = ScenarioRecord.id(.subscription, "money-history", "music")
    let spent = Captured()
    try Flow(
      id: "accrue.subscriptions.confirm-due", title: "A charge that came due is confirmed from Overview, once", app: "Accrue", tags: ["money", "subscriptions"],
      launch: AccrueLaunch.moneyHistory, coverageExemptions: .menuButtons,
      steps: [
        Step("Open Overview with a charge due since June 14", expected: "The charge waits for the owner, and one not due yet doesn't.") { context in
          try context.open(.overview)
          spent.text = try context.labelText(of: MoneyAccessibilityID.overviewSpentTotal("EUR"))
        } assertions: { context in
          try context.reveal(MoneyAccessibilityID.overviewDueConfirm(music))
          try context.requireAbsent(
            MoneyAccessibilityID.overviewDueConfirm(ScenarioRecord.id(.subscription, "money-history", "cloud")), because: "it renews on June 20")
        },
        Step("Confirm it", expected: "The charge is counted in the month and leaves the card.") { context in
          try context.press(MoneyAccessibilityID.overviewDueConfirm(music))
        } assertions: { context in
          try context.expectLabel(MoneyAccessibilityID.overviewDueNotice, contains: ["Music streaming"])
          try context.waitForAbsence(MoneyAccessibilityID.overviewDueConfirm(music))
          try context.expectChange(of: MoneyAccessibilityID.overviewSpentTotal("EUR"), from: spent.text, by: Decimal(string: "10.99") ?? 0)
        },
        Step("Open Subscriptions", expected: "Its cycle can't be confirmed again, and it renews on July 14.") { context in
          try context.open(.subscriptions)
        } assertions: { context in
          try context.expectLabel(MoneyAccessibilityID.subscriptionRow(music), contains: ["Jul 14"])
          try context.requireAbsent(MoneyAccessibilityID.subscriptionRowConfirm(music), because: "the cycle was confirmed on Overview")
        },
      ]
    ).run(in: self)
  }

  @MainActor
  func testShouldAddPauseAndResumeASubscription() throws {
    let radio = Captured()
    try Flow(
      id: "accrue.subscriptions.add-pause-resume", title: "A paused subscription stops counting a month and counts again once resumed", app: "Accrue",
      tags: ["money", "subscriptions"], launch: AccrueLaunch.everythingDefault, coverageExemptions: .menuButtons,
      steps: [
        Step("Add a monthly subscription", expected: "It is listed with its price.") { context in
          try context.open(.subscriptions)
          try context.tap(MoneyAccessibilityID.subscriptionsAdd)
          try context.enter("Radio", into: MoneyAccessibilityID.subscriptionFormName)
          try context.enter("5", into: MoneyAccessibilityID.subscriptionFormAmount)
          try context.tap(MoneyAccessibilityID.subscriptionFormSave)
          try context.waitForAbsence(MoneyAccessibilityID.subscriptionFormSave)
        } assertions: { context in
          radio.text = try context.row(named: "Radio", prefix: MoneyRowPrefix.subscription).uuidString
          try context.expectLabel(MoneyAccessibilityID.subscriptionRow(try radio.id()), contains: ["€5.00"])
        },
        Step("Pause it", expected: "It can't be confirmed, and Overview counts nothing a month.") { context in
          try context.press(MoneyAccessibilityID.subscriptionRow(try radio.id()))
          try context.press(MoneyAccessibilityID.subscriptionFormPause)
          try context.waitForAbsence(MoneyAccessibilityID.subscriptionFormPause)
          try context.waitForAbsence(MoneyAccessibilityID.subscriptionRowConfirm(try radio.id()))
          try context.open(.overview)
        } assertions: { context in
          try context.expectLabel(MoneyAccessibilityID.overviewSubscriptionsMonthly, contains: [], excludes: ["€5.00"])
        },
        Step("Resume it", expected: "Overview counts it again.") { context in
          try context.open(.subscriptions)
          try context.press(MoneyAccessibilityID.subscriptionRowResume(try radio.id()))
          try context.open(.overview)
        } assertions: { context in
          try context.expectLabel(MoneyAccessibilityID.overviewSubscriptionsMonthly, contains: ["€5.00"])
        },
      ]
    ).run(in: self)
  }
}
