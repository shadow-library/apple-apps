import Foundation
import ShadowUITesting
import XCTest

extension FlowContext {
  func enter(_ text: String, into identifier: String, file: StaticString = #filePath, line: UInt = #line) throws {
    try reveal(identifier, file: file, line: line)
    try type(text, into: identifier, file: file, line: line)
  }

  /// A tap puts the caret where it lands: the Mac selects the whole field first, and the phone taps at a trailing-aligned text's end, again if iOS put the caret before it.
  func clearAndEnter(_ text: String, into identifier: String, file: StaticString = #filePath, line: UInt = #line) throws {
    let field = try reveal(identifier, file: file, line: line)
    #if os(macOS)
      try tap(identifier, file: file, line: line)
      field.typeKey("a", modifierFlags: .command)
      field.typeText(text)
    #else
      let typed = (field.value as? String) ?? ""
      for _ in 0..<3 {
        field.coordinate(withNormalizedOffset: CGVector(dx: 0.98, dy: 0.5)).tap()
        field.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: typed.count + 2))
        let left = (field.value as? String) ?? ""
        if left.isEmpty || left == field.placeholderValue { break }
      }
      field.typeText(text)
    #endif
  }

  /// A segmented picker's segments are buttons on the phone and radio buttons on the Mac.
  func tapSegment(_ title: String, of identifier: String, file: StaticString = #filePath, line: UInt = #line) throws {
    let picker = try reveal(identifier, file: file, line: line)
    let segment = device.kind == .mac ? picker.radioButtons[title] : picker.buttons[title]
    guard segment.waitForExistence(timeout: Self.defaultTimeout) else { throw FlowExpectationFailure("“\(title)” is not a segment of \(identifier)", file: file, line: line) }
    segment.tapOrClick()
  }

  /// Picks the option that starts with `option`: a button labelled so on the phone, an item of the picker's own menu titled so on the Mac.
  func choose(_ option: String, in picker: String, file: StaticString = #filePath, line: UInt = #line) throws {
    try press(picker, file: file, line: line)
    try pick(option, in: picker, file: file, line: line)
  }

  /// Picks from the picker, already open.
  func pick(_ option: String, in picker: String, file: StaticString = #filePath, line: UInt = #line) throws {
    let item = self.option(option, in: picker)
    guard item.waitForExistence(timeout: Self.defaultTimeout) else { throw FlowExpectationFailure("\(picker) offers no option “\(option)”", file: file, line: line) }
    item.tapOrClick()
  }

  /// Whether the picker, already open, offers the option that starts with `option`.
  func expectOption(_ option: String, in picker: String, offered: Bool, file: StaticString = #filePath, line: UInt = #line) throws {
    let item = self.option(option, in: picker)
    guard (offered ? item.waitForExistence(timeout: Self.defaultTimeout) : item.exists) == offered else {
      throw FlowExpectationFailure("\(picker) \(offered ? "doesn’t offer" : "offers") “\(option)”", file: file, line: line)
    }
  }

  private func option(_ option: String, in picker: String) -> XCUIElement {
    device.choose(
      phone: app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@ AND NOT (identifier == %@)", option, picker)),
      mac: element(picker).menuItems.matching(NSPredicate(format: "title BEGINSWITH %@", option))
    ).firstMatch
  }

  /// A context menu opens on a long press on the phone and a right click on the Mac.
  func openMenu(of identifier: String, file: StaticString = #filePath, line: UInt = #line) throws {
    let target = try reveal(identifier, file: file, line: line)
    #if os(macOS)
      target.rightClick()
    #else
      target.press(forDuration: 1.2)
    #endif
  }

  /// A compact date picker opens its calendar from the button inside it; the calendar then steps to `month` ("June 2026").
  func openCalendar(_ identifier: String, showing month: String, file: StaticString = #filePath, line: UInt = #line) throws {
    let picker = try reveal(identifier, file: file, line: line)
    let button = picker.buttons.firstMatch
    (button.exists ? button : picker).tapOrClick()
    let shown = app.buttons.matching(identifier: "DatePicker.Show").firstMatch
    guard shown.waitForExistence(timeout: Self.defaultTimeout) else { throw FlowExpectationFailure("\(identifier) opened no calendar", file: file, line: line) }
    guard let target = Self.month(month) else { throw FlowExpectationFailure("“\(month)” is not a month", file: file, line: line) }
    for _ in 0..<24 {
      let current = (shown.value as? String) ?? ""
      if current == month { return }
      guard let showing = Self.month(current) else { throw FlowExpectationFailure("The calendar shows “\(current)”", file: file, line: line) }
      app.buttons.matching(identifier: showing > target ? "DatePicker.PreviousMonth" : "DatePicker.NextMonth").firstMatch.tapOrClick()
    }
    throw FlowExpectationFailure("The calendar never showed \(month)", file: file, line: line)
  }

  func closeCalendar(file: StaticString = #filePath, line: UInt = #line) throws {
    let dismiss = app.buttons.matching(identifier: "PopoverDismissRegion").firstMatch
    guard dismiss.waitForExistence(timeout: 5) else { throw FlowExpectationFailure("No calendar is open", file: file, line: line) }
    dismiss.tapOrClick()
  }

  func chooseDay(_ text: String, file: StaticString = #filePath, line: UInt = #line) throws {
    let day = try day(text, file: file, line: line)
    guard day.isEnabled else { throw FlowExpectationFailure("\(text) cannot be chosen", file: file, line: line) }
    day.tapOrClick()
  }

  func expectDayDisabled(_ text: String, file: StaticString = #filePath, line: UInt = #line) throws {
    guard try !day(text, file: file, line: line).isEnabled else { throw FlowExpectationFailure("\(text) can be chosen", file: file, line: line) }
  }

  func expectDayEnabled(_ text: String, file: StaticString = #filePath, line: UInt = #line) throws {
    guard try day(text, file: file, line: line).isEnabled else { throw FlowExpectationFailure("\(text) cannot be chosen", file: file, line: line) }
  }

  private func day(_ text: String, file: StaticString, line: UInt) throws -> XCUIElement {
    let day = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", text)).firstMatch
    guard day.waitForExistence(timeout: 5) else {
      let days = app.datePickers.buttons.allElementsBoundByIndex.map(\.label)
      throw FlowExpectationFailure("The calendar shows no day “\(text)”: \(days)", file: file, line: line)
    }
    return day
  }

  private static func month(_ text: String) -> Date? {
    try? Date(text, strategy: Date.ParseStrategy(format: "\(month: .wide) \(year: .defaultDigits)", locale: Locale(identifier: "en_US"), timeZone: .gmt))
  }
}

extension FlowContext {
  func openExpenseForm(file: StaticString = #filePath, line: UInt = #line) throws {
    try open(.overview, file: file, line: line)
    try tap(device.kind == .phone ? NavigationAccessibilityID.quickAddExpense : MoneyAccessibilityID.overviewAddExpense, file: file, line: line)
    try waitFor(MoneyAccessibilityID.expenseFormAmount, file: file, line: line)
  }

  func saveExpenseForm(file: StaticString = #filePath, line: UInt = #line) throws {
    try tap(MoneyAccessibilityID.expenseFormSave, file: file, line: line)
    try waitForAbsence(MoneyAccessibilityID.expenseFormSave, file: file, line: line)
  }

  func addExpense(
    amount: String, note: String? = nil, currency: String? = nil, on date: (month: String, day: String)? = nil, file: StaticString = #filePath, line: UInt = #line
  ) throws {
    try openExpenseForm(file: file, line: line)
    try enter(amount, into: MoneyAccessibilityID.expenseFormAmount, file: file, line: line)
    if let currency { try choose(currency, in: MoneyAccessibilityID.expenseFormCurrency, file: file, line: line) }
    if let date {
      try openCalendar(MoneyAccessibilityID.expenseFormDate, showing: date.month, file: file, line: line)
      try chooseDay(date.day, file: file, line: line)
      try closeCalendar(file: file, line: line)
    }
    if let note { try enter(note, into: MoneyAccessibilityID.expenseFormNote, file: file, line: line) }
    try saveExpenseForm(file: file, line: line)
    try waitFor(AccrueScreen.overview.anchor, file: file, line: line)
  }

  func openMainBudget(file: StaticString = #filePath, line: UInt = #line) throws {
    try openBudget(ScenarioRecord.main, file: file, line: line)
  }

  func openBudget(_ id: UUID, file: StaticString = #filePath, line: UInt = #line) throws {
    try open(.budgets, file: file, line: line)
    try press(MoneyAccessibilityID.budgetRow(id), file: file, line: line)
    try waitFor(MoneyAccessibilityID.budgetFormLimit, file: file, line: line)
  }

  func addGoal(named name: String, target: String, file: StaticString = #filePath, line: UInt = #line) throws {
    try tap(MoneyAccessibilityID.goalsAdd, file: file, line: line)
    try enter(name, into: MoneyAccessibilityID.goalFormName, file: file, line: line)
    try enter(target, into: MoneyAccessibilityID.goalFormTarget, file: file, line: line)
    try tap(MoneyAccessibilityID.goalFormSave, file: file, line: line)
    try waitForAbsence(MoneyAccessibilityID.goalFormSave, file: file, line: line)
    try waitFor(MoneyAccessibilityID.goalsAdd, file: file, line: line)
  }
}

extension FlowContext {
  /// The phone's presets sit in a row above the tabs that scrolls sideways, so one past its edge is dragged into reach.
  func tapPreset(_ preset: UUID, file: StaticString = #filePath, line: UInt = #line) throws {
    guard device.kind == .phone else { return try press(MoneyAccessibilityID.presetChip(preset), file: file, line: line) }
    let identifier = NavigationAccessibilityID.quickAddPreset(preset.uuidString)
    let chip = try waitFor(identifier, file: file, line: line)
    for _ in 0..<3 where !chip.isHittable { app.scrollViews.containing(.any, identifier: identifier).allElementsBoundByIndex.last?.swipeLeft() }
    try tap(identifier, file: file, line: line)
  }
}
