import Foundation
import ShadowUITesting
import XCTest

extension FlowContext {
  func labelText(of identifier: String, file: StaticString = #filePath, line: UInt = #line) throws -> String {
    Self.text(of: try reveal(identifier, file: file, line: line))
  }

  func expectLabel(
    _ identifier: String, contains needles: [String], excludes: [String] = [], timeout: TimeInterval = 10, file: StaticString = #filePath, line: UInt = #line
  ) throws {
    try reveal(identifier, file: file, line: line)
    let isMet = { (label: String) in needles.allSatisfy(label.contains) && !excludes.contains(where: label.contains) }
    let label = pollText(of: identifier, for: timeout, until: isMet)
    guard needles.allSatisfy(label.contains) else {
      throw FlowExpectationFailure("\(identifier) reads “\(label)”, which lacks \(needles.filter { !label.contains($0) })", file: file, line: line)
    }
    guard !excludes.contains(where: label.contains) else {
      throw FlowExpectationFailure("\(identifier) reads “\(label)”, which holds \(excludes.filter(label.contains))", file: file, line: line)
    }
  }

  func expectErrorCode(_ identifier: String, _ code: String, file: StaticString = #filePath, line: UInt = #line) throws {
    try reveal(identifier, file: file, line: line)
    let holdsCode = { (value: String) in value.contains(code) }
    let value = poll(for: 10, until: holdsCode) {
      let failure = self.element(identifier)
      return ([failure] + failure.descendants(matching: .any).allElementsBoundByIndex).flatMap { [$0.displayedText, $0.textValue ?? ""] }.joined(separator: " ")
    }
    guard value.contains(code) else { throw FlowExpectationFailure("\(identifier) holds “\(value)”, which lacks the code \(code)", file: file, line: line) }
  }

  /// The first euro amount in the element's text moves by `delta` from what it read before.
  func expectChange(of identifier: String, from before: String, by delta: Decimal, file: StaticString = #filePath, line: UInt = #line) throws {
    guard let start = Self.firstEuros(in: before) else { throw FlowExpectationFailure("“\(before)” holds no euro amount", file: file, line: line) }
    try reveal(identifier, file: file, line: line)
    let label = pollText(of: identifier, for: 10) { Self.firstEuros(in: $0) == start + delta }
    guard Self.firstEuros(in: label) == start + delta else {
      throw FlowExpectationFailure("\(identifier) went from “\(before)” to “\(label)”, not by €\(delta)", file: file, line: line)
    }
  }

  func expectText(_ text: String, file: StaticString = #filePath, line: UInt = #line) throws {
    let match = app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", text)).firstMatch
    guard match.waitForExistence(timeout: Self.defaultTimeout) else { throw FlowExpectationFailure("Nothing on screen reads “\(text)”", file: file, line: line) }
  }

  func expectDisabled(_ identifier: String, file: StaticString = #filePath, line: UInt = #line) throws {
    try waitFor(identifier, file: file, line: line)
    try waitUntil("\(identifier) to be disabled", timeout: 10, file: file, line: line) { !self.element(identifier).isEnabled }
  }

  func expectEnabled(_ identifier: String, file: StaticString = #filePath, line: UInt = #line) throws {
    try waitFor(identifier, file: file, line: line)
    try waitUntil("\(identifier) to be enabled", timeout: 10, file: file, line: line) { self.element(identifier).isEnabled }
  }

  func expectAbove(_ upper: String, _ lower: String, file: StaticString = #filePath, line: UInt = #line) throws {
    try reveal(lower, file: file, line: line)
    try waitFor(upper, file: file, line: line)
    try waitUntil("\(upper) to be above \(lower)", timeout: 10, file: file, line: line) { self.element(upper).frame.minY < self.element(lower).frame.minY }
  }

  /// The menu's toggle on iOS, and on every device the row's state, since a Mac menu item exposes no checkmark.
  func expectEssential(_ category: String, _ essential: Bool, file: StaticString = #filePath, line: UInt = #line) throws {
    let toggle = try waitFor(MoneyAccessibilityID.categoryRowEssential(category), file: file, line: line)
    if device.kind != .mac, (toggle.isSelected || toggle.textValue == "1") != essential {
      throw FlowExpectationFailure("The Essential toggle of \(category) is not \(essential ? "on" : "off")", file: file, line: line)
    }
    let states = essential ? ["essential", "essential-by-default"] : ["not-essential"]
    try waitUntil("\(category) to be \(essential ? "essential" : "not essential")", file: file, line: line) {
      states.contains { self.exists(MoneyAccessibilityID.categoryRowEssentialState(category, $0)) }
    }
  }

  /// The history card sits below the expense's details, so the last detail row is revealed first.
  func expectRefundLines(_ count: Int, file: StaticString = #filePath, line: UInt = #line) throws {
    try reveal(MoneyAccessibilityID.expenseLogged, file: file, line: line)
    try waitUntil("\(count) refund lines in the edit history", timeout: 10, file: file, line: line) { self.identifiers(withPrefix: MoneyRowPrefix.refundLine).count == count }
  }

  /// Overview loads its expenses after its totals, so the card, and the count under the rows when there are any, are revealed first.
  func expenseRow(named name: String, file: StaticString = #filePath, line: UInt = #line) throws -> UUID {
    try reveal(MoneyAccessibilityID.overviewExpensesHeading, file: file, line: line)
    if exists(MoneyAccessibilityID.expensesCount) { try reveal(MoneyAccessibilityID.expensesCount, file: file, line: line) }
    return try row(named: name, prefix: MoneyRowPrefix.expense, file: file, line: line)
  }

  /// A row reads `name` in its own label or, when its children aren't combined, in one of theirs. A list builds its rows only near the screen.
  func row(named name: String, prefix: String, file: StaticString = #filePath, line: UInt = #line) throws -> UUID {
    let rows = app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH %@", prefix))
    let labelled = rows.matching(NSPredicate(format: "label CONTAINS %@", name)).firstMatch
    let containing = rows.containing(NSPredicate(format: "label CONTAINS %@", name)).firstMatch
    for _ in 0..<Self.lazyScrolls {
      if let id = rowID(in: [labelled, containing], prefix: prefix, timeout: 5) { return id }
      #if os(iOS)
        app.swipeUp(velocity: .slow)
      #endif
    }
    throw FlowExpectationFailure("No row under \(prefix) reads “\(name)”", file: file, line: line)
  }

  private static let lazyScrolls = 6

  private func rowID(in candidates: [XCUIElement], prefix: String, timeout: TimeInterval) -> UUID? {
    let deadline = Date().addingTimeInterval(timeout)
    repeat {
      for candidate in candidates where candidate.exists {
        guard let id = UUID(uuidString: String(candidate.identifier.dropFirst(prefix.count))) else { continue }
        return id
      }
      RunLoop.current.run(until: Date().addingTimeInterval(0.25))
    } while Date() < deadline
    return nil
  }

  private func pollText(of identifier: String, for timeout: TimeInterval, until isMet: (String) -> Bool) -> String {
    poll(for: timeout, until: isMet) { Self.text(of: self.element(identifier)) }
  }

  private func poll(for timeout: TimeInterval, until isMet: (String) -> Bool, _ read: () -> String) -> String {
    let deadline = Date().addingTimeInterval(timeout)
    var text = read()
    while Date() < deadline, !isMet(text) {
      RunLoop.current.run(until: Date().addingTimeInterval(0.25))
      text = read()
    }
    return text
  }

  /// A container such as a callout carries its identifier but no label of its own, so its text is its descendants' labels.
  private static func text(of element: XCUIElement) -> String {
    guard element.displayedText.isEmpty else { return plain(element.displayedText) }
    return element.descendants(matching: .any).allElementsBoundByIndex.map { plain($0.displayedText) }.filter { !$0.isEmpty }.joined(separator: " ")
  }

  private static func plain(_ text: String) -> String {
    text.replacingOccurrences(of: "\u{00A0}", with: " ").replacingOccurrences(of: "\u{202F}", with: " ")
  }

  private static func firstEuros(in text: String) -> Decimal? {
    guard let match = text.firstMatch(of: /€([0-9,]+\.[0-9]{2})/) else { return nil }
    return Decimal(string: match.1.replacingOccurrences(of: ",", with: ""))
  }
}
