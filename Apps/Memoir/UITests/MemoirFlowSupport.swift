import ShadowUITesting
import XCTest

enum MemoirModuleKey: String, CaseIterable {
  case hero
  case quests
  case money
  case journal
  case meals
  case body
}

enum MemoirOnboardingStep: CaseIterable {
  case purpose
  case day
  case currency
  case quest
  case schedule
  case strictness
  case budget
  case ready

  var marker: String {
    switch self {
    case .purpose: OnboardingAccessibilityID.purposeCustom
    case .day: OnboardingAccessibilityID.dayWake
    case .currency: OnboardingAccessibilityID.currencyHome
    case .quest: OnboardingAccessibilityID.questName
    case .schedule: OnboardingAccessibilityID.scheduleDay("monday")
    case .strictness: OnboardingAccessibilityID.strictnessOption("goal")
    case .budget: OnboardingAccessibilityID.budgetLimit
    case .ready: OnboardingAccessibilityID.footerCreate
    }
  }
}

extension FlowContext {
  static let negativeTimeout: TimeInterval = 8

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
    try waitUntil("“\(identifier)” to be present (\(reason))", timeout: Self.defaultTimeout, file: file, line: line) { self.exists(identifier) }
  }

  func requireValue(_ identifier: String, _ expected: String, because reason: String, file: StaticString = #filePath, line: UInt = #line) throws {
    try waitFor(identifier, file: file, line: line)
    try waitUntil("“\(identifier)” to read \(expected) (\(reason)); it reads \(valueText(of: identifier))", timeout: Self.defaultTimeout, file: file, line: line) {
      self.element(identifier).value as? String == expected
    }
  }

  func requireLabel(of identifier: String, containing fragment: String, because reason: String, file: StaticString = #filePath, line: UInt = #line) throws {
    try waitFor(identifier, file: file, line: line)
    try waitUntil("“\(identifier)” to say “\(fragment)” (\(reason)); it says “\(element(identifier).label)”", timeout: Self.defaultTimeout, file: file, line: line) {
      self.element(identifier).label.localizedCaseInsensitiveContains(fragment)
    }
  }

  func valueText(of identifier: String) -> String {
    guard let value = element(identifier).value else { return "no value" }
    return String(describing: value)
  }

  func identifiers(withPrefix prefix: String) -> [XCUIElement] {
    app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH %@", prefix)).allElementsBoundByIndex
  }

  func firstIdentifier(withPrefix prefix: String, file: StaticString = #filePath, line: UInt = #line) throws -> String {
    guard let element = identifiers(withPrefix: prefix).first(where: \.exists) else {
      throw FlowExpectationFailure("No element has an identifier starting with “\(prefix)”", file: file, line: line)
    }
    return element.identifier
  }

  func hasIdentifier(withPrefix prefix: String) -> Bool {
    app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH %@", prefix)).firstMatch.exists
  }

  func requireNoIdentifier(withPrefix prefix: String, because reason: String, file: StaticString = #filePath, line: UInt = #line) throws {
    try waitUntil("no element whose identifier starts with “\(prefix)” (\(reason))", timeout: Self.negativeTimeout, file: file, line: line) {
      !self.hasIdentifier(withPrefix: prefix)
    }
  }

  func requireSelected(_ identifier: String, file: StaticString = #filePath, line: UInt = #line) throws {
    try waitFor(identifier, file: file, line: line)
    try waitUntil("“\(identifier)” to be selected", timeout: Self.defaultTimeout, file: file, line: line) { self.element(identifier).isSelected }
  }

  func dismissKeyboard() {
    guard app.keyboards.firstMatch.exists else { return }
    let returnKey = app.keyboards.buttons.matching(NSPredicate(format: "label IN {'return', 'Return', 'done', 'Done'}")).firstMatch
    if returnKey.exists {
      returnKey.tap()
    } else {
      element(OnboardingAccessibilityID.headerTitle).swipeDown()
    }
    _ = app.keyboards.firstMatch.waitForNonExistence(timeout: 5)
  }

  func press(_ identifier: String, file: StaticString = #filePath, line: UInt = #line) throws {
    try reveal(identifier, file: file, line: line)
    try tap(identifier, file: file, line: line)
  }

  func flip(_ identifier: String, file: StaticString = #filePath, line: UInt = #line) throws {
    try reveal(identifier, file: file, line: line)
    try toggle(identifier, file: file, line: line)
  }

  func leaveToSettingsRoot(file: StaticString = #filePath, line: UInt = #line) throws {
    guard device.kind == .phone else { return }
    try goBack(file: file, line: line)
  }

  func goBack(file: StaticString = #filePath, line: UInt = #line) throws {
    let back = app.navigationBars.buttons.matching(identifier: "BackButton").firstMatch
    guard back.waitForExistence(timeout: 5) else { throw FlowExpectationFailure("No back button is on screen", file: file, line: line) }
    back.tap()
  }

  var showsTabBar: Bool { app.tabBars.firstMatch.exists }

  func tabOrSidebar(_ tab: String, destination: String) -> String {
    device.choose(phone: NavigationAccessibilityID.tab(tab), mac: NavigationAccessibilityID.sidebarRow(destination))
  }

  func openSettings(file: StaticString = #filePath, line: UInt = #line) throws {
    if exists(SettingsAccessibilityID.rootFeatures) { return }
    try tap(device.choose(phone: NavigationAccessibilityID.toolbarLink("settings"), mac: NavigationAccessibilityID.sidebarRow("settings")), file: file, line: line)
    try reveal(SettingsAccessibilityID.rootFeatures, file: file, line: line)
  }

  func openFeatures(file: StaticString = #filePath, line: UInt = #line) throws {
    let anchor = SettingsAccessibilityID.featuresToggle(MemoirModuleKey.hero.rawValue)
    if exists(anchor) { return }
    try openSettings(file: file, line: line)
    try press(SettingsAccessibilityID.rootFeatures, file: file, line: line)
    try waitFor(anchor, file: file, line: line)
  }

  func reopenFeatures(file: StaticString = #filePath, line: UInt = #line) throws {
    let anchor = SettingsAccessibilityID.featuresToggle(MemoirModuleKey.hero.rawValue)
    if exists(anchor) { return }
    if !exists(SettingsAccessibilityID.rootFeatures), !exists(NavigationAccessibilityID.toolbarLink("settings")), !exists(NavigationAccessibilityID.sidebarRow("settings")) {
      try goBack(file: file, line: line)
    }
    try openFeatures(file: file, line: line)
  }

  func setModule(_ module: MemoirModuleKey, on: Bool, confirmPause: Bool = false, file: StaticString = #filePath, line: UInt = #line) throws {
    let toggle = SettingsAccessibilityID.featuresToggle(module.rawValue)
    try reopenFeatures(file: file, line: line)
    try flip(toggle, file: file, line: line)
    if confirmPause { try press(SettingsAccessibilityID.featuresPauseConfirm, file: file, line: line) }
    try reopenFeatures(file: file, line: line)
    try requireValue(toggle, on ? "1" : "0", because: "\(module.rawValue) was turned \(on ? "on" : "off")", file: file, line: line)
  }

  func continueOnboarding(to step: MemoirOnboardingStep, file: StaticString = #filePath, line: UInt = #line) throws {
    dismissKeyboard()
    try press(OnboardingAccessibilityID.footerContinue, file: file, line: line)
    try waitFor(step.marker, file: file, line: line)
  }

  func enterQuestName(_ name: String, file: StaticString = #filePath, line: UInt = #line) throws {
    try type(name + "\n", into: OnboardingAccessibilityID.questName, file: file, line: line)
    try waitFor(MemoirOnboardingStep.schedule.marker, file: file, line: line)
  }

  func finishOnboarding(file: StaticString = #filePath, line: UInt = #line) throws {
    dismissKeyboard()
    try press(OnboardingAccessibilityID.footerCreate, file: file, line: line)
    try waitForAbsence(OnboardingAccessibilityID.footerCreate, file: file, line: line)
  }

  func requireOnboardingAbsent(_ steps: MemoirOnboardingStep..., file: StaticString = #filePath, line: UInt = #line) throws {
    for step in steps { try requireAbsent(step.marker, because: "the path has no \(step) step", file: file, line: line) }
  }
}

extension FlowContext {
  func openDestination(tab: String, destination: String, file: StaticString = #filePath, line: UInt = #line) throws {
    switch device.kind {
    case .phone:
      try tap(NavigationAccessibilityID.tab(tab), file: file, line: line)
      if tab != destination { try tap(NavigationAccessibilityID.toolbarLink(destination), file: file, line: line) }
    case .pad, .mac:
      try tap(NavigationAccessibilityID.sidebarRow(destination), file: file, line: line)
    }
  }

  func requireLogEntries(present: [String], absent: [String], file: StaticString = #filePath, line: UInt = #line) throws {
    switch device.kind {
    case .phone:
      try tap(NavigationAccessibilityID.tab("log"), file: file, line: line)
      for entry in present { try requirePresent(NavigationAccessibilityID.logHubRow(entry), because: "\(entry) is on", file: file, line: line) }
      for entry in absent { try requireAbsent(NavigationAccessibilityID.logHubRow(entry), because: "\(entry) is off", file: file, line: line) }
      try tap(NavigationAccessibilityID.tab("today"), file: file, line: line)
    case .pad, .mac:
      for entry in present { try requirePresent(NavigationAccessibilityID.sidebarRow(entry), because: "\(entry) is on", file: file, line: line) }
      for entry in absent { try requireAbsent(NavigationAccessibilityID.sidebarRow(entry), because: "\(entry) is off", file: file, line: line) }
    }
  }
}

extension FlowContext {
  func returnToRoot(file: StaticString = #filePath, line: UInt = #line) throws {
    guard device.kind == .phone else { return }
    var attempts = 0
    while !exists(NavigationAccessibilityID.toolbarLink("settings")), attempts < 4 {
      try goBack(file: file, line: line)
      attempts += 1
    }
  }

  func openReflect(_ destination: String, file: StaticString = #filePath, line: UInt = #line) throws {
    switch device.kind {
    case .phone:
      try returnToRoot(file: file, line: line)
      try tap(NavigationAccessibilityID.toolbarMenu("reflect"), file: file, line: line)
      try tap(NavigationAccessibilityID.toolbarMenuItem(destination), file: file, line: line)
    case .pad, .mac:
      try tap(NavigationAccessibilityID.sidebarRow(destination), file: file, line: line)
    }
  }

  func openLogEntry(_ entry: String, file: StaticString = #filePath, line: UInt = #line) throws {
    switch device.kind {
    case .phone:
      try returnToRoot(file: file, line: line)
      try tap(NavigationAccessibilityID.tab("log"), file: file, line: line)
      try tap(NavigationAccessibilityID.logHubRow(entry), file: file, line: line)
    case .pad, .mac:
      try tap(NavigationAccessibilityID.sidebarRow(entry), file: file, line: line)
    }
  }

  func identifierPrefix(of sample: String) -> String {
    String(sample.dropLast(UUID().uuidString.count))
  }

  func requireHistoryFilter(_ kind: String, present: Bool, file: StaticString = #filePath, line: UInt = #line) throws {
    try openReflect("history", file: file, line: line)
    let filter = ReflectAccessibilityID.historyFilter(kind)
    try waitFor(ReflectAccessibilityID.historyFilterAll, file: file, line: line)
    if present {
      try requirePresent(filter, because: "\(kind) records are listed", file: file, line: line)
    } else {
      try requireAbsent(filter, because: "\(kind) records are hidden", file: file, line: line)
    }
    try returnToRoot(file: file, line: line)
  }
}

extension FlowContext {
  func requireWeeklyReviewMoney(present: Bool, file: StaticString = #filePath, line: UInt = #line) throws {
    try openReflect("weeklyReview", file: file, line: line)
    try waitFor(ReflectAccessibilityID.reviewStep("kept"), file: file, line: line)
    try press(ReflectAccessibilityID.reviewContinue, file: file, line: line)
    if present {
      try requirePresent(ReflectAccessibilityID.reviewMoneyFacts, because: "Money is on", file: file, line: line)
    } else {
      try waitUntil("the review's next step", file: file, line: line) {
        self.exists(ReflectAccessibilityID.reviewStep("body")) || self.exists(ReflectAccessibilityID.reviewStep("reflect"))
      }
      try requireAbsent(ReflectAccessibilityID.reviewMoneyFacts, because: "Money is off", file: file, line: line)
    }
    try returnToRoot(file: file, line: line)
  }

  func logMeal(named name: String, file: StaticString = #filePath, line: UInt = #line) throws {
    try openLogEntry("meals", file: file, line: line)
    try press(LogAccessibilityID.mealsAdd, file: file, line: line)
    try type(name, into: LogAccessibilityID.mealEntryName, file: file, line: line)
    try confirmSheet(LogAccessibilityID.mealEntrySave, file: file, line: line)
    try waitUntil("the logged meal to be listed", file: file, line: line) { self.hasIdentifier(withPrefix: LogAccessibilityID.meal("")) }
    if device.kind == .phone { try goBack(file: file, line: line) }
  }
}

extension FlowContext {
  func selectedTab() -> String? {
    for tab in ["today", "plan", "log", "money", "hero"] where element(NavigationAccessibilityID.tab(tab)).exists && element(NavigationAccessibilityID.tab(tab)).isSelected {
      return tab
    }
    return nil
  }
}

extension FlowContext {
  static let tabTitles = ["today": "Today", "plan": "Plan", "hero": "Hero"]

  /// SwiftUI does not apply a Tab's accessibility identifier to a tab re-inserted at runtime, so such a tab is found by its en_US title.
  @discardableResult
  func requireReAddedTab(_ tab: String, file: StaticString = #filePath, line: UInt = #line) throws -> XCUIElement {
    guard device.kind == .phone, let title = Self.tabTitles[tab] else {
      throw FlowExpectationFailure("“\(tab)” has no re-added tab button to find on \(device.kind.rawValue)", file: file, line: line)
    }
    let button = app.tabBars.buttons[title]
    try waitUntil("the re-added “\(title)” tab to be present", file: file, line: line) { button.exists }
    return button
  }

  func openReAddedTab(_ tab: String, showing screen: String, file: StaticString = #filePath, line: UInt = #line) throws {
    try requireReAddedTab(tab, file: file, line: line).tap()
    try requirePresent(screen, because: "the \(tab) tab opens its screen", file: file, line: line)
  }
}

extension FlowContext {
  private static var questActionsPrefix: String { TodayAccessibilityID.questsRowActions("") }

  func questKeys() -> [String] {
    identifiers(withPrefix: Self.questActionsPrefix).filter(\.exists).map { String($0.identifier.dropFirst(Self.questActionsPrefix.count)) }
  }

  func firstQuestKey(file: StaticString = #filePath, line: UInt = #line) throws -> String {
    try waitUntil("an open quest on Today", file: file, line: line) { !self.questKeys().isEmpty }
    guard let key = questKeys().first else { throw FlowExpectationFailure("Today lists no quest", file: file, line: line) }
    return key
  }

  func openQuestActions(_ key: String, file: StaticString = #filePath, line: UInt = #line) throws {
    try tap(TodayAccessibilityID.questsRowActions(key), file: file, line: line)
    try waitFor(TodayAccessibilityID.actionSheetMenu("complete"), file: file, line: line)
  }

  func chooseQuestAction(_ action: String, step: String, file: StaticString = #filePath, line: UInt = #line) throws {
    try tap(TodayAccessibilityID.actionSheetMenu(action), file: file, line: line)
    try waitFor(TodayAccessibilityID.actionSheetStep(step), file: file, line: line)
  }

  func closeQuestActions(file: StaticString = #filePath, line: UInt = #line) throws {
    try tap(TodayAccessibilityID.actionSheetClose, file: file, line: line)
    try waitForAbsence(TodayAccessibilityID.actionSheetClose, file: file, line: line)
  }

  func requireText(in identifier: String, containing fragment: String, because reason: String, file: StaticString = #filePath, line: UInt = #line) throws {
    try waitFor(identifier, file: file, line: line)
    let texts = element(identifier).descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", fragment))
    try waitUntil("“\(identifier)” to hold “\(fragment)” (\(reason))", file: file, line: line) { texts.firstMatch.exists }
  }

  func isEnabled(_ identifier: String) -> Bool { element(identifier).isEnabled }

  func enter(_ text: String, into identifier: String, replacing: Bool = false, file: StaticString = #filePath, line: UInt = #line) throws {
    try reveal(identifier, file: file, line: line)
    try tap(identifier, file: file, line: line)
    let field = element(identifier)
    let erased = replacing ? String(repeating: XCUIKeyboardKey.delete.rawValue, count: (field.value as? String)?.count ?? 0) : ""
    field.typeText(erased + text)
  }

  func number(in identifier: String, file: StaticString = #filePath, line: UInt = #line) throws -> Int {
    try waitFor(identifier, file: file, line: line)
    let digits = element(identifier).label.filter(\.isNumber)
    guard let value = Int(digits) else { throw FlowExpectationFailure("“\(identifier)” has no number in “\(element(identifier).label)”", file: file, line: line) }
    return value
  }
}
