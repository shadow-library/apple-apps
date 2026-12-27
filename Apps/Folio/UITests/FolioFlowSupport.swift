import Foundation
import ShadowCore
import ShadowUITesting
import XCTest

extension [CoverageExemption] {
  /// SwiftUI's Menu nests a bare button inside the identified one.
  nonisolated static let menuButtons: [CoverageExemption] = [.nested(.button, in: .button)]
  /// Links and mentions inside a page's text are ranges of that text, which take no identifier, and iOS exposes the paragraphs of a text as text views of their own.
  nonisolated static let pageText: [CoverageExemption] = [.descendants(of: .textView), .role(.link)]
  /// A date picker's own fields, and the stepper the Mac draws beside them.
  nonisolated static let dateFields: [CoverageExemption] = [.descendants(of: .datePicker), .role(.stepper)]
  /// The button iOS puts beside an active `.searchable` field, and the tip it shows over the keyboard the first time a device types.
  nonisolated static let systemTyping: [CoverageExemption] = [.label("Close"), .label("Continue")]
  /// What any screen of the workspace may have on it.
  nonisolated static let folio: [CoverageExemption] = menuButtons + pageText + dateFields + systemTyping
}

/// Something a flow learns on its way, such as the id of a page it made.
final class Captured {
  var text = ""
}

extension FlowContext {
  static let negativeTimeout: TimeInterval = 8
  static let launchTimeout: TimeInterval = 90

  /// Return, as each system's typed events name it.
  static let returnKey: String = {
    #if os(macOS)
      XCUIKeyboardKey.return.rawValue
    #else
      "\n"
    #endif
  }()

  func exists(_ identifier: String) -> Bool { element(identifier).exists }

  func waitUntil(_ description: String, timeout: TimeInterval = FlowContext.defaultTimeout, file: StaticString = #filePath, line: UInt = #line, _ condition: () -> Bool) throws {
    let deadline = Date().addingTimeInterval(timeout)
    while Date() < deadline {
      if condition() { return }
      RunLoop.current.run(until: Date().addingTimeInterval(0.25))
    }
    guard condition() else { throw FlowExpectationFailure("Timed out after \(Int(timeout)) s waiting for \(description)", file: file, line: line) }
  }

  func requirePresent(_ identifier: String, because reason: String, file: StaticString = #filePath, line: UInt = #line) throws {
    try waitUntil("“\(identifier)” to be present (\(reason))", file: file, line: line) { self.exists(identifier) }
  }

  func requireAbsent(_ identifier: String, because reason: String, file: StaticString = #filePath, line: UInt = #line) throws {
    try waitUntil("“\(identifier)” to be absent (\(reason))", timeout: Self.negativeTimeout, file: file, line: line) { !self.exists(identifier) }
  }

  func requireValue(_ identifier: String, _ expected: String, because reason: String, file: StaticString = #filePath, line: UInt = #line) throws {
    try waitFor(identifier, file: file, line: line)
    try waitUntil("“\(identifier)” to read “\(expected)” (\(reason)); it reads “\(words(of: element(identifier)))”", file: file, line: line) {
      self.words(of: self.element(identifier)) == expected
    }
  }

  func requireValue(_ identifier: String, containing fragment: String, because reason: String, file: StaticString = #filePath, line: UInt = #line) throws {
    try waitFor(identifier, file: file, line: line)
    try waitUntil("“\(identifier)” to hold “\(fragment)” (\(reason)); it reads “\(words(of: element(identifier)))”", file: file, line: line) {
      self.words(of: self.element(identifier)).contains(fragment)
    }
  }

  /// What an element says: a field's or a value's text, or else its label.
  func words(of element: XCUIElement) -> String {
    guard element.exists else { return "" }
    let value = element.textValue ?? ""
    return value.isEmpty ? element.displayedText : value
  }

  func identifiers(withPrefix prefix: String) -> [XCUIElement] { matching(prefix).allElementsBoundByIndex }
  func first(withPrefix prefix: String) -> XCUIElement { matching(prefix).firstMatch }

  /// The row with this start of an id that names something of the owner's.
  func row(withPrefix prefix: String, naming words: String) -> XCUIElement {
    app.descendants(matching: .any)
      .matching(NSPredicate(format: "identifier BEGINSWITH %@ AND (label CONTAINS %@ OR title CONTAINS %@ OR value CONTAINS %@)", prefix, words, words, words)).firstMatch
  }

  private func matching(_ prefix: String) -> XCUIElementQuery {
    app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH %@", prefix))
  }

  func requireCount(_ count: Int, withPrefix prefix: String, because reason: String, file: StaticString = #filePath, line: UInt = #line) throws {
    try waitUntil("\(count) elements whose ids start with “\(prefix)” (\(reason)); there are \(identifiers(withPrefix: prefix).count)", file: file, line: line) {
      self.identifiers(withPrefix: prefix).count == count
    }
  }

  func press(_ identifier: String, file: StaticString = #filePath, line: UInt = #line) throws {
    try reveal(identifier, file: file, line: line)
    try tap(identifier, file: file, line: line)
  }

  /// A button that is offered only once what it needs is there.
  func pressEnabled(_ identifier: String, file: StaticString = #filePath, line: UInt = #line) throws {
    try waitFor(identifier, file: file, line: line)
    try waitUntil("“\(identifier)” to be enabled", file: file, line: line) { self.element(identifier).isEnabled }
    try tap(identifier, file: file, line: line)
  }

  /// A context menu opens on a long press under a finger and a right click on the Mac.
  func openMenu(of identifier: String, file: StaticString = #filePath, line: UInt = #line) throws {
    let target = try reveal(identifier, file: file, line: line)
    #if os(macOS)
      target.rightClick()
    #else
      target.press(forDuration: 1.2)
    #endif
  }

  /// Everything the New button offers besides a page.
  func openNewMenu(file: StaticString = #filePath, line: UInt = #line) throws {
    if device.kind == .mac {
      try tap(LibraryAccessibilityID.sidebarNewMenu, file: file, line: line)
    } else {
      try openMenu(of: LibraryAccessibilityID.sidebarNew, file: file, line: line)
    }
  }

  /// An item of an open menu. SwiftUI hands none of a menu's ids to the Mac, where the title finds the item. On iOS a menu taller than the screen scrolls inside itself and
  /// builds an item only near the screen.
  func chooseItem(_ identifier: String, titled title: String, file: StaticString = #filePath, line: UInt = #line) throws {
    #if os(iOS)
      let item = element(identifier)
      for _ in 0..<Self.menuScrolls where !(item.waitForExistence(timeout: 2) && item.isHittable) {
        let menu = app.collectionViews.allElementsBoundByIndex.last
        menu?.swipeUp()
      }
      try tap(identifier, file: file, line: line)
    #else
      // The menu bar's items are in the app as well, and those of a closed menu have no place on screen.
      let items = app.menuItems.matching(NSPredicate(format: "title == %@", title))
      let shown = { items.allElementsBoundByIndex.first(where: \.isHittable) }
      if (try? waitUntil("“\(title)”", timeout: 5) { shown() != nil }) != nil {
        shown()?.click()
      } else {
        // XCUITest does not see the items of a menu that a popover opened. The open menu takes the title and Return, as it does from the owner.
        app.typeText(title + Self.returnKey)
      }
    #endif
  }

  private static let menuScrolls = 6

  /// A segmented picker's segments take its identifier, so they are chosen by position. The Mac draws the picker as radio buttons.
  func segment(_ index: Int, of identifier: String, file: StaticString = #filePath, line: UInt = #line) throws -> XCUIElement {
    let picker = app.segmentedControls[identifier]
    let radio = app.radioGroups[identifier]
    try waitUntil("the “\(identifier)” picker", file: file, line: line) { picker.exists || radio.exists }
    return picker.exists ? picker.buttons.element(boundBy: index) : radio.radioButtons.element(boundBy: index)
  }

  func chooseSegment(_ index: Int, of identifier: String, file: StaticString = #filePath, line: UInt = #line) throws {
    try segment(index, of: identifier, file: file, line: line).tapOrClick()
  }

  /// A radio button says that it is on in its value, and a segment by being selected.
  func requireSegment(_ index: Int, of identifier: String, because reason: String, file: StaticString = #filePath, line: UInt = #line) throws {
    let segment = try segment(index, of: identifier, file: file, line: line)
    try waitUntil("segment \(index + 1) of “\(identifier)” to be chosen (\(reason))", file: file, line: line) { segment.isSelected || segment.value as? Int == 1 }
  }

  func requireInsideWindow(_ identifier: String, file: StaticString = #filePath, line: UInt = #line) throws {
    let frame = try waitFor(identifier, file: file, line: line).frame
    let window = app.windows.firstMatch.frame
    guard frame.minX >= window.minX, frame.maxX <= window.maxX else {
      throw FlowExpectationFailure("“\(identifier)” runs past the window's sides", file: file, line: line)
    }
  }

  /// Chooses from a picker that opens a menu. Its options carry ids, but SwiftUI does not hand the ids of a picker's options to every menu, so they are found by position then.
  func chooseOption(_ identifier: String, at index: Int, of picker: String, file: StaticString = #filePath, line: UInt = #line) throws {
    try press(picker, file: file, line: line)
    let named = element(identifier)
    if named.waitForExistence(timeout: 2), named.isHittable { return named.tapOrClick() }
    let menu = app.collectionViews.allElementsBoundByIndex.last
    let options = device.kind == .mac ? element(picker).menuItems : menu?.buttons
    guard let option = options?.element(boundBy: index), option.waitForExistence(timeout: 5) else {
      throw FlowExpectationFailure("“\(picker)” offers no option \(index + 1)", file: file, line: line)
    }
    option.tapOrClick()
  }

  /// A switch says whether it is on in its value, on iOS as text and on the Mac as a number.
  func requireSwitch(_ identifier: String, isOn: Bool, because reason: String, file: StaticString = #filePath, line: UInt = #line) throws {
    try reveal(identifier, file: file, line: line)
    try waitUntil("“\(identifier)” to be \(isOn ? "on" : "off") (\(reason))", file: file, line: line) { self.element(identifier).textValue == (isOn ? "1" : "0") }
  }

  func pressKey(_ key: String, _ modifiers: XCUIElement.KeyModifierFlags = .command) { app.typeKey(key, modifierFlags: modifiers) }
}

enum FolioScreen: String {
  case home, search, templates, conflicts, trash
}

extension FlowContext {
  var isPhone: Bool { device.kind == .phone }

  func anchor(of screen: FolioScreen) -> String {
    switch screen {
    case .home: device.choose(phone: LibraryAccessibilityID.sidebarNew, pad: LibraryAccessibilityID.homeNewPage, mac: LibraryAccessibilityID.homeNewPage)
    case .search: SearchAccessibilityID.field
    case .templates: TemplatesAccessibilityID.listNew
    case .conflicts: HistoryAccessibilityID.conflictsList
    case .trash: LibraryAccessibilityID.trashEmpty
    }
  }

  func waitForLaunch(file: StaticString = #filePath, line: UInt = #line) throws {
    if device.kind == .pad {
      let home = LibraryAccessibilityID.sidebarPlace("home")
      try waitUntil("the workspace", timeout: Self.launchTimeout, file: file, line: line) { self.exists(home) || self.app.buttons["Show Sidebar"].firstMatch.exists }
      return try showSidebar(file: file, line: line)
    }
    try waitFor(isPhone ? AppAccessibilityID.tab("workspace") : LibraryAccessibilityID.sidebarPlace("home"), timeout: Self.launchTimeout, file: file, line: line)
  }

  func open(_ screen: FolioScreen, file: StaticString = #filePath, line: UInt = #line) throws {
    if isPhone {
      leavePushedScreens()
      switch screen {
      case .home, .conflicts, .trash:
        try tap(AppAccessibilityID.tab("workspace"), file: file, line: line)
        leavePushedScreens()
        if screen != .home { try press(LibraryAccessibilityID.sidebarPlace(screen.rawValue), file: file, line: line) }
      case .search, .templates:
        try tap(AppAccessibilityID.tab(screen.rawValue), file: file, line: line)
        leavePushedScreens()
      }
    } else {
      try showSidebar(file: file, line: line)
      try press(LibraryAccessibilityID.sidebarPlace(screen.rawValue), file: file, line: line)
    }
    try waitFor(anchor(of: screen), file: file, line: line)
    // What Home is asked about on a phone stands in the sidebar here.
    if screen != .home { uncover() } else if !isPhone { try showSidebar(file: file, line: line) }
  }

  /// An iPad held upright may start with its sidebar put away, behind the split view's own button.
  func showSidebar(file: StaticString = #filePath, line: UInt = #line) throws {
    let home = element(LibraryAccessibilityID.sidebarPlace("home"))
    if home.waitForExistence(timeout: 5), home.isHittable || device.kind == .mac { return }
    let toggle = app.buttons["Show Sidebar"].firstMatch
    if toggle.exists { toggle.tapOrClick() }
    try waitUntil("the sidebar", file: file, line: line) { home.exists }
  }

  /// The workspace's list with its favorites, pages and tags: a phone's first tab, and the sidebar elsewhere.
  func showWorkspace(file: StaticString = #filePath, line: UInt = #line) throws {
    if isPhone { try open(.home, file: file, line: line) } else { try showSidebar(file: file, line: line) }
  }

  /// An iPad held upright lays its sidebar over the screen beside it, and over what a flow taps next.
  func uncover() {
    guard device.kind == .pad else { return }
    let (window, hide) = (app.windows.firstMatch.frame, app.buttons["Hide Sidebar"].firstMatch)
    guard window.height > window.width, hide.exists else { return }
    hide.tapOrClick()
    _ = app.buttons["Show Sidebar"].firstMatch.waitForExistence(timeout: 2)
  }

  /// Opens a page from the workspace's list. `parents` are the pages around it, the outermost first, whose branches are opened on the way when they are closed.
  func openPage(_ page: String, inside parents: [String] = [], titled title: String, file: StaticString = #filePath, line: UInt = #line) throws {
    try showWorkspace(file: file, line: line)
    for (parent, child) in zip(parents, parents.dropFirst() + [page]) {
      try reveal(FolioRow.outline(parent), file: file, line: line)
      if !element(FolioRow.outline(child)).waitForExistence(timeout: 2) { try press(FolioRow.expand(parent), file: file, line: line) }
    }
    try press(FolioRow.outline(page), file: file, line: line)
    try requireValue(PageAccessibilityID.title, title, because: "the page opens under its title", file: file, line: line)
    uncover()
  }

  func openTasks(file: StaticString = #filePath, line: UInt = #line) throws {
    try openPage(Seeded.page("tasks"), titled: "Tasks", file: file, line: line)
    try waitFor(DatabaseAccessibilityID.barOptions, file: file, line: line)
  }

  /// Opens the menu of the page on screen and takes an item of it.
  func choosePageOption(_ identifier: String, titled title: String, file: StaticString = #filePath, line: UInt = #line) throws {
    try tap(PageAccessibilityID.options, file: file, line: line)
    try chooseItem(identifier, titled: title, file: file, line: line)
  }

  /// Makes a page at the top of the workspace, with the title typed first and Return to make it.
  func newPage(titled title: String, file: StaticString = #filePath, line: UInt = #line) throws {
    try open(.home, file: file, line: line)
    uncover()
    try tap(anchor(of: .home), file: file, line: line)
    try type(title + Self.returnKey, into: LibraryAccessibilityID.newTitle, file: file, line: line)
    try requireValue(PageAccessibilityID.title, title, because: "Return makes the page and opens it", file: file, line: line)
  }

  static let macBackButton = "chevron.backward"

  /// The system's back button: in the navigation bar on iOS, and in the Mac window's toolbar, where SwiftUI names it after its symbol.
  var backButton: XCUIElement {
    device.choose(phone: app.navigationBars.buttons.matching(identifier: "BackButton"), mac: app.toolbars.buttons.matching(identifier: Self.macBackButton)).firstMatch
  }

  func goBack(file: StaticString = #filePath, line: UInt = #line) throws {
    guard backButton.waitForExistence(timeout: 5) else { throw FlowExpectationFailure("No back button is on screen", file: file, line: line) }
    try waitUntil("the back button to take a tap", file: file, line: line) { self.backButton.isHittable }
    backButton.tapOrClick()
  }

  func leavePushedScreens() {
    let back = backButton
    for _ in 0..<6 {
      guard back.waitForExistence(timeout: 1), back.isHittable else { return }
      back.tapOrClick()
      RunLoop.current.run(until: Date().addingTimeInterval(0.6))
    }
  }
}

extension FlowContext {
  /// The texts of the page on screen, from top to bottom.
  var pageTexts: [XCUIElement] { identifiers(withPrefix: FolioRow.texts) }

  /// Types where the caret is.
  func write(_ text: String) { app.typeText(text) }

  /// The text of this block, found by what the owner wrote in it.
  func text(reading words: String) -> XCUIElement {
    app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH %@ AND value CONTAINS %@", FolioRow.texts, words)).firstMatch
  }

  func requireText(_ words: String, because reason: String, file: StaticString = #filePath, line: UInt = #line) throws {
    try waitUntil("a block that reads “\(words)” (\(reason))", file: file, line: line) { self.text(reading: words).exists }
  }

  func requireNoText(_ words: String, because reason: String, file: StaticString = #filePath, line: UInt = #line) throws {
    try waitUntil("no block to read “\(words)” (\(reason))", timeout: Self.negativeTimeout, file: file, line: line) { !self.text(reading: words).exists }
  }

  /// Puts the caret behind the last word of a text. A tap to the right of a line lands there on iOS; the Mac's keys go there from wherever a click landed.
  func placeCaret(atEndOf text: XCUIElement) {
    #if os(macOS)
      text.click()
      app.typeKey(.downArrow, modifierFlags: .command)
      app.typeKey(.rightArrow, modifierFlags: .command)
    #else
      text.coordinate(withNormalizedOffset: CGVector(dx: 0.98, dy: 0.8)).tap()
    #endif
  }

  /// Types a slash and a command's name and takes the first row of the menu, which on the Mac is a panel of its own that Return reaches and a click may not.
  func chooseSlashCommand(_ command: String, file: StaticString = #filePath, line: UInt = #line) throws {
    write("/\(command)")
    #if os(iOS)
      try tap(TextBlockAccessibilityID.menuRow(command), file: file, line: line)
    #else
      RunLoop.current.run(until: Date().addingTimeInterval(1))
      write(Self.returnKey)
    #endif
  }

  /// The Mac has undo as a key, and iOS in the page's menu.
  func undo(file: StaticString = #filePath, line: UInt = #line) throws {
    if device.kind == .mac { pressKey("z") } else { try choosePageOption(PageAccessibilityID.optionsUndo, titled: "Undo", file: file, line: line) }
  }

  func redo(file: StaticString = #filePath, line: UInt = #line) throws {
    if device.kind == .mac { pressKey("z", [.command, .shift]) } else { try choosePageOption(PageAccessibilityID.optionsRedo, titled: "Redo", file: file, line: line) }
  }
}
