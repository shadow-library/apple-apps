import Foundation
import ShadowCore
import ShadowUITesting
import XCTest

enum AccrueLaunch {
  static let fresh = UITestLaunch(scenario: "fresh")
  static let everythingDefault = UITestLaunch(scenario: "everything-default")
  static let moneyHistory = UITestLaunch(scenario: "money-history")
  static let goalReady = UITestLaunch(scenario: "goal-ready")
}

enum AccrueScreen: String {
  case overview
  case expenses
  case budgets
  case subscriptions
  case savings
  case categories
  case presets
  case ask
  case settings

  var anchor: String {
    switch self {
    case .overview: MoneyAccessibilityID.overviewExpensesHeading
    case .expenses: MoneyAccessibilityID.expensesFilters
    case .budgets: MoneyAccessibilityID.budgetsAdd
    case .subscriptions: MoneyAccessibilityID.subscriptionsAdd
    case .savings: MoneyAccessibilityID.goalsAdd
    case .categories: MoneyAccessibilityID.categoryRowMenu("groceries")
    case .presets: MoneyAccessibilityID.presetsAdd
    case .ask: AskAccessibilityID.question
    case .settings: SettingsAccessibilityID.rootSync
    }
  }
}

enum ScenarioRecord: String {
  case budget
  case goal
  case expense
  case preset
  case subscription

  // Must match AccrueUITestScenario.recordID and BudgetRecord.monthlyID(for:), which the UI-test target can't link; a drift fails the flows loudly.
  static let main = derivedID("com.shadow.library.accruecore.monthly-budget", "EUR")
  static let dollars = derivedID("com.shadow.library.accruecore.monthly-budget", "USD")

  static func id(_ purpose: ScenarioRecord, _ scenario: String, _ key: String) -> UUID {
    derivedID("com.shadow.library.accruecore.uitest.\(purpose.rawValue)", "\(scenario).\(key)")
  }
}

enum MoneyRowPrefix {
  private static let probe = UUID(uuid: (0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0))

  static let expense = String(MoneyAccessibilityID.expenseRow(probe).dropLast(probe.uuidString.count))
  static let overviewBudget = String(MoneyAccessibilityID.overviewBudget(probe).dropLast(probe.uuidString.count))
  static let budget = String(MoneyAccessibilityID.budgetRow(probe).dropLast(probe.uuidString.count))
  static let goal = String(MoneyAccessibilityID.goalRow(probe).dropLast(probe.uuidString.count))
  static let preset = String(MoneyAccessibilityID.presetRow(probe).dropLast(probe.uuidString.count))
  static let subscription = String(MoneyAccessibilityID.subscriptionRow(probe).dropLast(probe.uuidString.count))
  static let savingsMonth = MoneyAccessibilityID.savingsMonth("EUR", "")
  static let refundLine = MoneyAccessibilityID.expenseRefundLine("")
}

/// The error codes `PresentedError` shows under a refusal, which flows match instead of its words.
enum FinanceCode {
  static let notOneOff = "accrue_finance.not_one_off"
  static let goalNotPurchased = "accrue_finance.goal_not_purchased"
  static let coolingOffNotMet = "accrue_finance.cooling_off_not_met"
}

final class Captured {
  var text = ""

  func id(file: StaticString = #filePath, line: UInt = #line) throws -> UUID {
    guard let id = UUID(uuidString: text) else { throw FlowExpectationFailure("No row id was captured (“\(text)”)", file: file, line: line) }
    return id
  }
}

extension CoverageExemption {
  /// The stepper a Mac date or time picker draws beside its field, which takes no identifier.
  nonisolated static let macDatePickerStepper = CoverageExemption.role(.stepper)
}

extension [CoverageExemption] {
  nonisolated static let datePickerParts: [CoverageExemption] = [.descendants(of: .datePicker)]
  /// SwiftUI's Menu nests a bare, unlabelled button inside the identified one, and the exemption can't name it.
  nonisolated static let menuButtons: [CoverageExemption] = datePickerParts + [.nested(.button, in: .button)]
  nonisolated static let systemCalendar: [CoverageExemption] = [.role(.datePicker)]
}

extension Set<UITestDevice.Kind> {
  /// The system calendar's month and day controls and its dismiss region exist only on the phone.
  nonisolated static let calendarDevices: Set<UITestDevice.Kind> = [.phone]
}

extension FlowContext {
  static let negativeTimeout: TimeInterval = 8
  /// AppKit's own identifiers for the Mac Settings scene's window and a window's close button.
  static let macSettingsWindow = "com_apple_SwiftUI_Settings_window"
  static let macCloseWindowButton = "_XCUI:CloseWindow"
  static let macBackButton = "chevron.backward"

  func exists(_ identifier: String) -> Bool { element(identifier).exists }

  func waitUntil(_ description: String, timeout: TimeInterval = FlowContext.defaultTimeout, file: StaticString = #filePath, line: UInt = #line, _ condition: () -> Bool) throws {
    let deadline = Date().addingTimeInterval(timeout)
    while Date() < deadline {
      if condition() { return }
      RunLoop.current.run(until: Date().addingTimeInterval(0.25))
    }
    guard condition() else { throw FlowExpectationFailure("Timed out after \(Int(timeout)) s waiting for \(description)", file: file, line: line) }
  }

  func requireAbsent(_ identifier: String, because reason: String, file: StaticString = #filePath, line: UInt = #line) throws {
    try waitUntil("“\(identifier)” to be absent (\(reason))", timeout: Self.negativeTimeout, file: file, line: line) { !self.exists(identifier) }
  }

  func requirePresent(_ identifier: String, because reason: String, file: StaticString = #filePath, line: UInt = #line) throws {
    try waitUntil("“\(identifier)” to be present (\(reason))", file: file, line: line) { self.exists(identifier) }
  }

  func requireValue(_ identifier: String, _ expected: String, because reason: String, file: StaticString = #filePath, line: UInt = #line) throws {
    try waitFor(identifier, file: file, line: line)
    try waitUntil("“\(identifier)” to read \(expected) (\(reason)); it reads \(element(identifier).textValue ?? "no value")", file: file, line: line) {
      self.element(identifier).textValue == expected
    }
  }

  func requireValue(_ identifier: String, containing fragment: String, because reason: String, file: StaticString = #filePath, line: UInt = #line) throws {
    try reveal(identifier, file: file, line: line)
    try waitUntil("“\(identifier)” to hold \(fragment) (\(reason)); it reads \(element(identifier).textValue ?? "no value")", file: file, line: line) {
      self.element(identifier).textValue?.contains(fragment) == true
    }
  }

  /// Watches the whole window rather than waiting for the element to go, since what is checked is that it never comes.
  func requireStaysAbsent(_ identifier: String, because reason: String, for window: TimeInterval = negativeTimeout, file: StaticString = #filePath, line: UInt = #line) throws {
    let deadline = Date().addingTimeInterval(window)
    repeat {
      if exists(identifier) { throw FlowExpectationFailure("“\(identifier)” is on screen, though \(reason)", file: file, line: line) }
      RunLoop.current.run(until: Date().addingTimeInterval(0.25))
    } while Date() < deadline
  }

  func identifiers(withPrefix prefix: String) -> [XCUIElement] {
    app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH %@", prefix)).allElementsBoundByIndex
  }

  func hasIdentifier(withPrefix prefix: String) -> Bool {
    app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH %@", prefix)).firstMatch.exists
  }

  func requireNoIdentifier(withPrefix prefix: String, because reason: String, file: StaticString = #filePath, line: UInt = #line) throws {
    try waitUntil("no element whose identifier starts with “\(prefix)” (\(reason))", timeout: Self.negativeTimeout, file: file, line: line) {
      !self.hasIdentifier(withPrefix: prefix)
    }
  }

  func press(_ identifier: String, file: StaticString = #filePath, line: UInt = #line) throws {
    try reveal(identifier, file: file, line: line)
    try tap(identifier, file: file, line: line)
  }

  func flip(_ identifier: String, file: StaticString = #filePath, line: UInt = #line) throws {
    try reveal(identifier, file: file, line: line)
    try toggle(identifier, file: file, line: line)
  }
}

extension FlowContext {
  func open(_ screen: AccrueScreen, file: StaticString = #filePath, line: UInt = #line) throws {
    guard device.kind == .phone else {
      try openRoot(NavigationAccessibilityID.sidebarRow(screen.rawValue), file: file, line: line)
      try waitFor(screen.anchor, file: file, line: line)
      return
    }
    switch screen {
    case .overview, .expenses, .budgets, .subscriptions, .savings:
      try openRoot(NavigationAccessibilityID.tab(screen.rawValue), file: file, line: line)
    case .categories, .presets:
      try open(.expenses, file: file, line: line)
      try tap(MoneyAccessibilityID.expensesMenu, file: file, line: line)
      try tap(MoneyAccessibilityID.expensesMenuLink(screen.rawValue), file: file, line: line)
    case .ask, .settings:
      try open(.overview, file: file, line: line)
      try tap(NavigationAccessibilityID.toolbarLink(screen.rawValue), file: file, line: line)
    }
    try waitFor(screen.anchor, file: file, line: line)
  }

  /// The phone hides its tab bar on a pushed screen, which is left first; one pushed in the tab, or under the sidebar row already chosen, is then left
  /// through its back buttons, so the destination shows its root.
  private func openRoot(_ item: String, file: StaticString, line: UInt) throws {
    try closeSettingsWindow(file: file, line: line)
    if device.kind == .phone, backButton.exists { leavePushedScreens() }
    try tap(item, file: file, line: line)
    leavePushedScreens()
  }

  private func leavePushedScreens() {
    let back = backButton
    for _ in 0..<6 {
      guard back.waitForExistence(timeout: 1), back.isHittable else { return }
      back.tapOrClick()
      _ = back.waitForNonExistence(timeout: 1)
    }
  }

  func closeSettingsWindow(file: StaticString = #filePath, line: UInt = #line) throws {
    let window = app.windows.matching(identifier: Self.macSettingsWindow).firstMatch
    guard device.kind == .mac, window.exists else { return }
    window.buttons.matching(identifier: Self.macCloseWindowButton).firstMatch.tapOrClick()
    guard window.waitForNonExistence(timeout: Self.negativeTimeout) else { throw FlowExpectationFailure("The Settings window did not close", file: file, line: line) }
  }

  /// The system's back button: in the phone's navigation bar, and in the Mac window's toolbar, where SwiftUI names it after its symbol.
  var backButton: XCUIElement {
    device.choose(phone: app.navigationBars.buttons.matching(identifier: "BackButton"), mac: app.toolbars.buttons.matching(identifier: Self.macBackButton)).firstMatch
  }

  func goBack(file: StaticString = #filePath, line: UInt = #line) throws {
    let back = backButton
    guard back.waitForExistence(timeout: 5) else { throw FlowExpectationFailure("No back button is on screen", file: file, line: line) }
    back.tapOrClick()
  }

  /// A frozen clock starts again at its instant on every launch, so time passes only by launching at a later one.
  func relaunch(at instant: String? = nil, waitingFor screen: AccrueScreen, file: StaticString = #filePath, line: UInt = #line) throws {
    var next = launch
    if let instant { next.clock = .fixed(try Date(instant, strategy: .iso8601), .frozen) }
    try relaunch(with: next, file: file, line: line)
    try waitFor(screen.anchor, timeout: Self.launchTimeout, file: file, line: line)
  }

  static let launchTimeout: TimeInterval = 90
}
