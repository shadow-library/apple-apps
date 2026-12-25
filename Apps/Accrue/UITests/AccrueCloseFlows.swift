import Foundation
import ShadowCore
import ShadowUITesting
import XCTest

nonisolated final class AccrueCloseFlows: XCTestCase {
  private static let tags = ["money", "close"]
  private static let may = MoneyAccessibilityID.savingsMonth("EUR", "2026-05-01")
  private static let june = MoneyAccessibilityID.savingsMonth("EUR", "2026-06-01")
  /// May spent €940.00, and 110% of its typical month of €1,010.00 less that is saved.
  private static let mayDeposit = "€171.00"
  /// June spent €190.00 before the clock moved to July, and 110% of its typical month of €970.00 less that is saved.
  private static let juneDeposit = "€877.00"

  @MainActor
  func testShouldCloseTheMonthInFrontOnce() throws {
    let standing = Captured()
    try Flow(
      id: "accrue.close.month-closes-in-front", title: "A month closes on its own once its late days are over, and only once", app: "Accrue", tags: Self.tags,
      launch: try CloseLaunch.periodDue(vault: .disk),
      steps: [
        Step("Open Savings on June 4", expected: "May is closed with its deposit.") { context in
          try context.waitForOverview()
          try context.open(.savings)
        } assertions: { context in
          try context.expectLabel(Self.may, contains: [Self.mayDeposit])
          standing.text = try context.labelText(of: MoneyAccessibilityID.savingsStanding("EUR"))
        },
        Step("Open the app again", expected: "May is listed once and savings are unchanged: nothing closed twice.") { context in
          try context.relaunch(waitingFor: .overview)
          try context.open(.savings)
        } assertions: { context in
          try context.expectLabel(Self.may, contains: [Self.mayDeposit])
          try context.expectOneClose(of: Self.may)
          try context.expectChange(of: MoneyAccessibilityID.savingsStanding("EUR"), from: standing.text, by: 0)
        },
      ]
    ).run(in: self)
  }

  @MainActor
  func testShouldCloseOnTheNextForeground() throws {
    var opened = Date()
    try Flow(
      id: "accrue.close.background-foreground", title: "A month that comes due while the app is in the background closes on the next foreground", app: "Accrue",
      tags: Self.tags, launch: try CloseLaunch.periodDue(at: "2026-06-03T23:59:10Z", clock: .running),
      steps: [
        Step("Open Savings fifty seconds before May may close", expected: "May is not closed yet.") { context in
          opened = Date()
          try context.waitForOverview()
          try context.open(.savings)
        } assertions: { context in
          try context.requireStaysAbsent(Self.may, because: "May may close only from June 4", for: 2)
        },
        Step("Keep the app in the background past midnight, then bring it to the front", expected: "May is closed with its deposit.", audit: .skip) { context in
          guard Date().timeIntervalSince(opened) < CloseLaunch.backgroundDeadline else {
            throw FlowExpectationFailure("The app took too long to open: midnight would pass in the foreground")
          }
          try context.requireStaysAbsent(Self.may, because: "midnight has not passed yet", for: 1)
          context.sendToBackground()
          Self.pause(until: opened.addingTimeInterval(CloseLaunch.pastMidnight))
          #if os(iOS)
            guard context.app.state != .runningForeground else { throw FlowExpectationFailure("The app is still in the foreground") }
          #endif
          context.bringToForeground()
          try context.waitFor(AccrueScreen.savings.anchor)
        } assertions: { context in
          try context.expectLabel(Self.may, contains: [Self.mayDeposit], timeout: FlowContext.defaultTimeout)
        },
      ]
    ).run(in: self)
  }

  @MainActor
  func testShouldKeepAClosedMonthWhenARefundComesLater() throws {
    let standing = Captured()
    let refunded = ScenarioRecord.id(.expense, "period-due", "home-2026-05-26")
    try Flow(
      id: "accrue.close.refund-after-close", title: "A refund entered after its month closed changes neither the deposit nor savings", app: "Accrue", tags: Self.tags,
      launch: try CloseLaunch.periodDue(at: "2026-06-07T10:00:00Z"),
      steps: [
        Step("Let May close", expected: "May is closed with its deposit.") { context in
          try context.waitForOverview()
          try context.open(.savings)
        } assertions: { context in
          try context.expectLabel(Self.may, contains: [Self.mayDeposit])
          standing.text = try context.labelText(of: MoneyAccessibilityID.savingsStanding("EUR"))
        },
        Step("Refund a May expense", expected: "The refund is saved on the closed month's expense.") { context in
          try context.open(.overview)
          try context.press(MoneyAccessibilityID.overviewPeriodPrevious)
          try context.press(MoneyAccessibilityID.expenseRow(refunded))
          try context.tap(MoneyAccessibilityID.expenseRefund)
          try context.tap(MoneyAccessibilityID.refundSave)
        } assertions: { context in
          try context.waitFor(MoneyAccessibilityID.expenseRefundedBadgeFull)
        },
        Step("Read savings again", expected: "May's deposit and savings do not change.") { context in
          try context.open(.savings)
        } assertions: { context in
          try context.expectLabel(Self.may, contains: [Self.mayDeposit])
          try context.expectChange(of: MoneyAccessibilityID.savingsStanding("EUR"), from: standing.text, by: 0)
        },
      ]
    ).run(in: self)
  }

  @MainActor
  func testShouldSayALateExpenseChangesNoClosedMonth() throws {
    let standing = Captured()
    try Flow(
      id: "accrue.close.late-expense", title: "An expense dated in a closed month is saved, and the form says what it leaves unchanged", app: "Accrue", tags: Self.tags,
      launch: try CloseLaunch.periodDue(at: "2026-06-07T10:00:00Z"), devices: .calendarDevices, coverageExemptions: .datePickerParts,
      steps: [
        Step("Let May close", expected: "May is closed with its deposit.") { context in
          try context.waitForOverview()
          try context.open(.savings)
        } assertions: { context in
          try context.expectLabel(Self.may, contains: [Self.mayDeposit])
          standing.text = try context.labelText(of: MoneyAccessibilityID.savingsStanding("EUR"))
        },
        Step("Date an expense in May", expected: "No day after today can be chosen, and the form says that May has closed.", coverageExemptions: .systemCalendar) { context in
          try context.openExpenseForm()
          try context.requireAbsent(MoneyAccessibilityID.expenseFormClosedNote, because: "June is open")
          try context.enter("50", into: MoneyAccessibilityID.expenseFormAmount)
          try context.openCalendar(MoneyAccessibilityID.expenseFormDate, showing: "June 2026")
          try context.expectDayDisabled("June 8")
          try context.closeCalendar()
          try context.openCalendar(MoneyAccessibilityID.expenseFormDate, showing: "May 2026")
          try context.chooseDay("May 20")
          try context.closeCalendar()
        } assertions: { context in
          try context.reveal(MoneyAccessibilityID.expenseFormClosedNote)
        },
        Step("Save it and read savings", expected: "It is saved, and May's deposit and savings do not change.") { context in
          try context.saveExpenseForm()
          try context.open(.savings)
        } assertions: { context in
          try context.expectLabel(Self.may, contains: [Self.mayDeposit])
          try context.expectChange(of: MoneyAccessibilityID.savingsStanding("EUR"), from: standing.text, by: 0)
        },
      ]
    ).run(in: self)
  }

  @MainActor
  func testShouldCloseEachDueMonthOnceAfterAQuit() throws {
    let standing = Captured()
    try Flow(
      id: "accrue.close.interrupted-run", title: "After quitting right after launch with two months due, each closes once", app: "Accrue", tags: Self.tags,
      launch: try CloseLaunch.periodDue(at: "2026-07-05T10:00:00Z", vault: .disk),
      steps: [
        Step("Quit right after launch, then open the app again", expected: "May and June are each closed once, each against the months before it.") { context in
          context.app.terminate()
          try context.relaunch(waitingFor: .overview)
          try context.open(.savings)
        } assertions: { context in
          try context.expectLabel(Self.may, contains: [Self.mayDeposit])
          try context.expectLabel(Self.june, contains: [Self.juneDeposit])
          for month in [Self.may, Self.june] { try context.expectOneClose(of: month) }
          standing.text = try context.labelText(of: MoneyAccessibilityID.savingsStanding("EUR"))
        },
        Step("Open it once more", expected: "Each month is still closed once and savings are unchanged.") { context in
          try context.relaunch(waitingFor: .overview)
          try context.open(.savings)
        } assertions: { context in
          for month in [Self.may, Self.june] { try context.expectOneClose(of: month) }
          try context.expectChange(of: MoneyAccessibilityID.savingsStanding("EUR"), from: standing.text, by: 0)
        },
      ]
    ).run(in: self)
  }

  @MainActor
  private static func pause(until instant: Date) {
    while Date() < instant { RunLoop.current.run(until: min(instant, Date().addingTimeInterval(1))) }
  }
}

private enum CloseLaunch {
  /// May may close from midnight UTC on June 4, fifty seconds after the background flow's clock starts.
  static let backgroundDeadline: TimeInterval = 35
  static let pastMidnight: TimeInterval = 65

  /// The scenario's own time zone, which the scenario's days are seeded in.
  static let zone = TimeZone(identifier: "Europe/Berlin")

  static func periodDue(at instant: String? = nil, vault: UITestLaunchOptions.Vault = .memory, clock: UITestLaunchOptions.ClockMode = .frozen) throws -> UITestLaunch {
    guard let instant else { return UITestLaunch(scenario: "period-due", timeZone: zone, vault: vault) }
    return UITestLaunch(scenario: "period-due", clock: .fixed(try Date(instant, strategy: .iso8601), clock), timeZone: zone, vault: vault)
  }
}

extension FlowContext {
  fileprivate func waitForOverview(file: StaticString = #filePath, line: UInt = #line) throws {
    try waitFor(AccrueScreen.overview.anchor, timeout: Self.launchTimeout, file: file, line: line)
  }

  fileprivate func expectOneClose(of month: String, file: StaticString = #filePath, line: UInt = #line) throws {
    try reveal(month, file: file, line: line)
    let rows = app.descendants(matching: .any).matching(identifier: month).count
    guard rows == 1 else { throw FlowExpectationFailure("Savings list \(month) \(rows) times, not once", file: file, line: line) }
  }
}
