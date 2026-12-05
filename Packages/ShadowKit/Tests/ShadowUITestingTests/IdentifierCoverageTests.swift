import CoreGraphics
import Foundation
import Testing

@testable import ShadowUITesting

@Suite("IdentifierCoverage", TestTimeLimit.quick)
struct IdentifierCoverageTests {
  private static let screen = CGRect(x: 0, y: 0, width: 400, height: 800)
  private static let spot = CGRect(x: 10, y: 10, width: 40, height: 20)

  private static func app(_ children: [UIElementNode]) -> UIElementNode { UIElementNode(role: .application, frame: screen, children: children) }

  @Test("should list every interactive role without an identifier", arguments: UIElementRole.interactive.sorted { $0.rawValue < $1.rawValue })
  func shouldListEveryInteractiveRole(role: UIElementRole) {
    let missing = IdentifierCoverage.missingIdentifiers(in: Self.app([UIElementNode(role: role, label: "Name", frame: Self.spot)]), exemptions: [])
    #expect(missing == ["\(role.displayName) “Name”"])
  }

  @Test("should ignore elements that are not interactive", arguments: [UIElementRole.other, .window, .alert, .keyboard, .application])
  func shouldIgnoreNonInteractiveElements(role: UIElementRole) {
    #expect(IdentifierCoverage.missingIdentifiers(in: Self.app([UIElementNode(role: role, label: "Name", frame: Self.spot)]), exemptions: []).isEmpty)
  }

  @Test("should accept any identifier but a blank or AppKit-generated one")
  func shouldAcceptRealIdentifiersOnly() {
    let tree = Self.app([
      UIElementNode(role: .button, identifier: "memoir.a", label: "A", frame: Self.spot),
      UIElementNode(role: .button, identifier: "_XCUI:CloseWindow", label: "Close", frame: Self.spot),
      UIElementNode(role: .button, identifier: "  ", label: "Blank", frame: Self.spot),
      UIElementNode(role: .button, identifier: "_NS:12", label: "Generated", frame: Self.spot),
    ])
    #expect(IdentifierCoverage.missingIdentifiers(in: tree) == ["Button “Blank”", "Button “Generated”"])
  }

  @Test("should skip elements with no frame or outside their window")
  func shouldSkipElementsThatAreNotOnScreen() {
    let window = UIElementNode(
      role: .window, frame: CGRect(x: 0, y: 0, width: 200, height: 200),
      children: [
        UIElementNode(role: .button, label: "Off", frame: CGRect(x: 0, y: 900, width: 40, height: 20)),
        UIElementNode(role: .button, label: "Empty", frame: .zero),
        UIElementNode(role: .button, label: "Right of the window", frame: CGRect(x: 300, y: 10, width: 40, height: 20)),
        UIElementNode(role: .button, label: "On", frame: Self.spot),
      ])
    #expect(IdentifierCoverage.missingIdentifiers(in: Self.app([window])) == ["Button “On”"])
  }

  @Test("should leave a search field and the buttons inside it out by default, but not a text field")
  func shouldExemptSearchFieldsOnlyByDefault() {
    let search = UIElementNode(
      role: .searchField, label: "Search", frame: Self.spot,
      children: [
        UIElementNode(role: .button, label: "Clear text", frame: Self.spot), UIElementNode(role: .button, label: "search", frame: Self.spot),
        UIElementNode(role: .button, label: "cancel", frame: Self.spot),
      ])
    let tree = Self.app([
      search, UIElementNode(role: .textField, label: "Note", frame: Self.spot, children: [UIElementNode(role: .button, label: "Clear Note", frame: Self.spot)]),
      UIElementNode(role: .secureTextField, label: "Key", frame: Self.spot),
    ])
    #expect(IdentifierCoverage.missingIdentifiers(in: tree) == ["Text field “Note”", "Button “Clear Note”", "Secure field “Key”"])
    #expect(
      IdentifierCoverage.missingIdentifiers(in: tree, exemptions: []).prefix(4) == ["Search field “Search”", "Button “Clear text”", "Button “search”", "Button “cancel”"])
  }

  @Test("should leave the keyboard, a segmented control's segments and a radio group's buttons out by default")
  func shouldExemptKeyboardSegmentsAndRadioButtonsByDefault() {
    let tree = Self.app([
      UIElementNode(role: .keyboard, frame: Self.spot, children: [UIElementNode(role: .button, label: "shift", frame: Self.spot)]),
      UIElementNode(
        role: .segmentedControl, identifier: "memoir.pace", frame: Self.spot, children: [UIElementNode(role: .button, label: "Fast", frame: Self.spot)]),
      UIElementNode(
        role: .radioGroup, identifier: "memoir.period", frame: Self.spot, children: [UIElementNode(role: .radioButton, label: "Monthly", frame: Self.spot)]),
    ])
    #expect(IdentifierCoverage.missingIdentifiers(in: tree).isEmpty)
    #expect(IdentifierCoverage.missingIdentifiers(in: tree, exemptions: []) == ["Button “shift”", "Button “Fast”", "Radio button “Monthly”"])
  }

  @Test("should leave a Mac scroll bar's page buttons and the split view's sidebar toggle out by default, but not another bare button")
  func shouldExemptMacScrollBarsAndSidebarToggleByDefault() {
    let tree = Self.app([
      UIElementNode(role: .scrollBar, frame: Self.spot, children: [UIElementNode(role: .button, frame: Self.spot)]),
      UIElementNode(role: .button, label: "Hide Sidebar", frame: Self.spot),
      UIElementNode(role: .button, label: "Show Sidebar", frame: Self.spot),
      UIElementNode(role: .button, label: "Add", frame: Self.spot),
    ])
    #expect(IdentifierCoverage.missingIdentifiers(in: tree) == ["Button “Add”"])
    #expect(
      IdentifierCoverage.missingIdentifiers(in: tree, exemptions: []) == ["Button without a label at (10, 10)", "Button “Hide Sidebar”", "Button “Show Sidebar”", "Button “Add”"])
  }

  @Test("should leave out the switch nested inside a SwiftUI toggle's identified switch")
  func shouldExemptSwitchNestedInToggle() {
    let toggle = UIElementNode(
      role: .switch, identifier: "memoir.remind", label: "Remind me", frame: Self.spot, children: [UIElementNode(role: .switch, frame: Self.spot)])
    let tree = Self.app([toggle])
    #expect(IdentifierCoverage.missingIdentifiers(in: tree).isEmpty)
    #expect(IdentifierCoverage.missingIdentifiers(in: tree, exemptions: []) == ["Switch without a label at (10, 10)"])
  }

  @Test("should leave out the bare button inside a SwiftUI menu's identified button, and still list a labelled one")
  func shouldExemptBareButtonNestedInMenu() {
    let menu = UIElementNode(
      role: .button, identifier: "novelforge.chat.composer.mode", label: "Mode", frame: Self.spot,
      children: [UIElementNode(role: .button, frame: Self.spot), UIElementNode(role: .button, label: "Info", frame: Self.spot)])
    #expect(IdentifierCoverage.missingIdentifiers(in: Self.app([menu])) == ["Button “Info”"])
    #expect(IdentifierCoverage.missingIdentifiers(in: Self.app([menu]), exemptions: []) == ["Button without a label at (10, 10)", "Button “Info”"])
  }

  @Test("should still list a bare button inside an outer button that has no identifier")
  func shouldListBareButtonInsideUnidentifiedButton() {
    let outer = UIElementNode(role: .button, label: "Mode", frame: Self.spot, children: [UIElementNode(role: .button, frame: Self.spot)])
    #expect(IdentifierCoverage.missingIdentifiers(in: Self.app([outer])) == ["Button “Mode”", "Button without a label at (10, 10)"])
  }

  @Test("should leave out the keyboard's input assistant and the Emoji key in the keyboard's window")
  func shouldExemptTheInputAssistant() {
    let keyboardWindow = UIElementNode(
      role: .window, frame: Self.screen,
      children: [
        UIElementNode(
          role: .other, identifier: "SystemInputAssistantView", frame: Self.spot,
          children: [UIElementNode(role: .other, frame: Self.spot, children: [UIElementNode(role: .button, label: "Login", frame: Self.spot)])]),
        UIElementNode(role: .keyboard, frame: Self.spot, children: [UIElementNode(role: .button, label: "shift", frame: Self.spot)]),
        UIElementNode(role: .other, frame: Self.spot, children: [UIElementNode(role: .button, label: "Emoji", frame: Self.spot)]),
      ])
    let appWindow = UIElementNode(role: .window, frame: Self.screen, children: [UIElementNode(role: .button, label: "Save", frame: Self.spot)])
    let tree = Self.app([appWindow, keyboardWindow])
    #expect(IdentifierCoverage.missingIdentifiers(in: tree) == ["Button “Save”"])
    #expect(IdentifierCoverage.missingIdentifiers(in: tree, exemptions: []) == ["Button “Save”", "Button “Login”", "Button “shift”", "Button “Emoji”"])
  }

  @Test("should still list an app's own Emoji button outside the keyboard's window")
  func shouldListAnAppsEmojiButton() {
    let tree = Self.app([UIElementNode(role: .button, label: "Emoji", frame: Self.spot)])
    #expect(IdentifierCoverage.missingIdentifiers(in: tree) == ["Button “Emoji”"])
  }

  @Test("should still list an Emoji button in the app's first window, even when the keyboard is reported inside it")
  func shouldListAnEmojiButtonInTheAppsFirstWindow() {
    let appWindow = UIElementNode(
      role: .window, frame: Self.screen,
      children: [
        UIElementNode(role: .button, label: "Emoji", frame: Self.spot),
        UIElementNode(role: .keyboard, frame: Self.spot, children: [UIElementNode(role: .button, label: "shift", frame: Self.spot)]),
      ])
    #expect(IdentifierCoverage.missingIdentifiers(in: Self.app([appWindow])) == ["Button “Emoji”"])
  }

  @Test("should still list a button inside a toggle's switch")
  func shouldListButtonInsideSwitch() {
    let toggle = UIElementNode(
      role: .switch, identifier: "memoir.remind", label: "Remind me", frame: Self.spot, children: [UIElementNode(role: .button, label: "Info", frame: Self.spot)])
    #expect(IdentifierCoverage.missingIdentifiers(in: Self.app([toggle])) == ["Button “Info”"])
  }

  @Test("should still list a top-level switch without an identifier")
  func shouldListBareTopLevelSwitch() {
    let tree = Self.app([UIElementNode(role: .switch, label: "Remind me", frame: Self.spot)])
    #expect(IdentifierCoverage.missingIdentifiers(in: tree) == ["Switch “Remind me”"])
  }

  @Test("should list a radio button outside a radio group")
  func shouldListLooseRadioButton() {
    let tree = Self.app([UIElementNode(role: .radioButton, label: "Monthly", frame: Self.spot)])
    #expect(IdentifierCoverage.missingIdentifiers(in: tree) == ["Radio button “Monthly”"])
  }

  @Test("should describe an element by label, then title, then position, once each")
  func shouldDescribeElements() {
    let tree = Self.app([
      UIElementNode(role: .button, label: "Done", frame: Self.spot),
      UIElementNode(role: .button, label: "Done", frame: CGRect(x: 10, y: 50, width: 40, height: 20)),
      UIElementNode(role: .popUpButton, title: "Currency", frame: Self.spot),
      UIElementNode(role: .textField, frame: CGRect(x: 12.7, y: 30, width: 40, height: 20)),
    ])
    #expect(IdentifierCoverage.missingIdentifiers(in: tree) == ["Button “Done”", "Pop-up button “Currency”", "Text field without a label at (12, 30)"])
  }

  @Test("should list the identifiers on screen for a failure message")
  func shouldListVisibleIdentifiers() {
    let tree = Self.app([
      UIElementNode(role: .other, identifier: "memoir.today", frame: Self.spot),
      UIElementNode(role: .button, identifier: "memoir.today", frame: Self.spot),
      UIElementNode(role: .button, identifier: "memoir.hidden", frame: .zero),
      UIElementNode(role: .button, identifier: "memoir.add", frame: Self.spot),
    ])
    #expect(tree.visibleIdentifiers() == ["memoir.today", "memoir.add"])
    #expect(tree.visibleIdentifiers(limit: 1) == ["memoir.today"])
  }
}
