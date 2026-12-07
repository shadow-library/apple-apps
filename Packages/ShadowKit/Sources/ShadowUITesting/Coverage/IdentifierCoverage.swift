import CoreGraphics
import Foundation

public enum UIElementRole: String, Sendable, CaseIterable {
  case application
  case window
  case keyboard
  case alert
  case button
  case textField
  case secureTextField
  case textView
  case searchField
  case `switch`
  case toggle
  case checkBox
  case picker
  case popUpButton
  case stepper
  case datePicker
  case menuButton
  case link
  case tab
  case segmentedControl
  case slider
  case radioGroup
  case radioButton
  case comboBox
  case scrollBar
  case other

  public static let interactive: Set<UIElementRole> = [
    .button, .textField, .secureTextField, .textView, .searchField, .switch, .toggle, .checkBox, .picker, .popUpButton, .stepper, .datePicker, .menuButton, .link, .tab,
    .segmentedControl, .slider, .radioGroup, .radioButton, .comboBox,
  ]

  var displayName: String {
    switch self {
    case .application: "Application"
    case .window: "Window"
    case .keyboard: "Keyboard"
    case .alert: "Alert"
    case .button: "Button"
    case .textField: "Text field"
    case .secureTextField: "Secure field"
    case .textView: "Text view"
    case .searchField: "Search field"
    case .switch: "Switch"
    case .toggle: "Toggle"
    case .checkBox: "Check box"
    case .picker: "Picker"
    case .popUpButton: "Pop-up button"
    case .stepper: "Stepper"
    case .datePicker: "Date picker"
    case .menuButton: "Menu button"
    case .link: "Link"
    case .tab: "Tab"
    case .segmentedControl: "Segmented control"
    case .slider: "Slider"
    case .radioGroup: "Radio group"
    case .radioButton: "Radio button"
    case .comboBox: "Combo box"
    case .scrollBar: "Scroll bar"
    case .other: "Element"
    }
  }
}

public struct UIElementNode: Sendable, Equatable {
  public var role: UIElementRole
  public var identifier: String
  public var label: String
  public var title: String
  public var frame: CGRect
  public var children: [UIElementNode]

  public init(role: UIElementRole, identifier: String = "", label: String = "", title: String = "", frame: CGRect, children: [UIElementNode] = []) {
    self.role = role
    self.identifier = identifier
    self.label = label
    self.title = title
    self.frame = frame
    self.children = children
  }

  public func visibleIdentifiers(limit: Int = 40) -> [String] {
    var seen: Set<String> = []
    var identifiers: [String] = []
    IdentifierCoverage.walk(self, bounds: frame.isEmpty ? nil : frame, ancestors: []) { node, _, isVisible in
      guard isVisible, !node.identifier.isEmpty, identifiers.count < limit, seen.insert(node.identifier).inserted else { return }
      identifiers.append(node.identifier)
    }
    return identifiers
  }
}

public enum CoverageExemption: Sendable, Equatable {
  case descendants(of: UIElementRole)
  case role(UIElementRole)
  case nested(UIElementRole, in: UIElementRole)
  /// An element of the role with neither an identifier nor a label whose nearest container-role ancestor carries an identifier.
  case unlabeledNested(UIElementRole, in: UIElementRole)
  /// A button with this label and no identifier in a window that holds the keyboard and is not the app's first window, where the app draws its own.
  case keyboardKey(label: String)
  /// Every element inside the element with this identifier, such as one of the system's own views.
  case inside(identifier: String)
  case label(String)
}

public enum IdentifierCoverage {
  /// The keyboard is the system's, the segments of a segmented control or the buttons of a radio group (a Mac picker) take the control's own identifier, and
  /// SwiftUI's `.searchable` field takes none, nor do the buttons inside it (iOS's clear button, the Mac's search and cancel buttons); flows find it as
  /// `searchFields`. SwiftUI's `Toggle` is an outer switch carrying the identifier, label and value, with the UIKit switch nested inside it bare; a switch with
  /// no identifier of its own that is not inside another switch is still listed. A SwiftUI `Menu` or `Picker` with a custom label is likewise an outer button
  /// with a bare button inside it. iOS puts the keyboard's suggestions in an input assistant view and its Emoji key beside the keyboard in the keyboard's window, not inside it.
  /// A Mac scroll bar's page buttons, the sidebar toggle a `NavigationSplitView` puts in the toolbar (iPad and Mac) and a sheet's grabber are the system's and
  /// take no identifier.
  public static let defaultExemptions: [CoverageExemption] = [
    .descendants(of: .keyboard), .descendants(of: .segmentedControl), .descendants(of: .radioGroup), .role(.searchField), .descendants(of: .searchField),
    .nested(.switch, in: .switch), .unlabeledNested(.button, in: .button), .inside(identifier: inputAssistantIdentifier), .keyboardKey(label: "Emoji"),
    .descendants(of: .scrollBar), .label("Hide Sidebar"), .label("Show Sidebar"), .label("Sheet Grabber"),
  ]

  static let inputAssistantIdentifier = "SystemInputAssistantView"

  /// AppKit gives some controls an `_NS:<n>` identifier of its own, which changes between builds.
  static let generatedIdentifierPrefix = "_NS:"

  /// A snapshot has no hit test, so "hittable" is read as a non-empty frame inside the element's window (or the app's frame).
  public static func missingIdentifiers(in root: UIElementNode, exemptions: [CoverageExemption] = defaultExemptions) -> [String] {
    var seen: Set<String> = []
    var missing: [String] = []
    walk(root, bounds: root.frame.isEmpty ? nil : root.frame, ancestors: []) { node, ancestors, isVisible in
      guard isVisible, UIElementRole.interactive.contains(node.role), !hasIdentifier(node), !isExempt(node, ancestors: ancestors, exemptions: exemptions) else {
        return
      }
      let description = describe(node)
      if seen.insert(description).inserted { missing.append(description) }
    }
    return missing
  }

  static func describe(_ node: UIElementNode) -> String {
    let name = [node.label, node.title].map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.first { !$0.isEmpty }
    guard let name else { return "\(node.role.displayName) without a label at (\(Int(node.frame.minX)), \(Int(node.frame.minY)))" }
    return "\(node.role.displayName) “\(name)”"
  }

  static func walk(
    _ node: UIElementNode, bounds: CGRect?, ancestors: [UIElementNode], visit: (_ node: UIElementNode, _ ancestors: [UIElementNode], _ isVisible: Bool) -> Void
  ) {
    let bounds = node.role == .window && !node.frame.isEmpty ? node.frame : bounds
    let isVisible = !node.frame.isEmpty && (bounds.map { $0.intersects(node.frame) } ?? true)
    visit(node, ancestors, isVisible)
    let path = ancestors + [node]
    for child in node.children { walk(child, bounds: bounds, ancestors: path, visit: visit) }
  }

  private static func hasIdentifier(_ node: UIElementNode) -> Bool {
    let identifier = node.identifier.trimmingCharacters(in: .whitespacesAndNewlines)
    return !identifier.isEmpty && !identifier.hasPrefix(generatedIdentifierPrefix)
  }

  private static func isExempt(_ node: UIElementNode, ancestors: [UIElementNode], exemptions: [CoverageExemption]) -> Bool {
    exemptions.contains { exemption in
      switch exemption {
      case .descendants(let role): ancestors.contains { $0.role == role }
      case .role(let role): node.role == role
      case .nested(let role, let container): node.role == role && ancestors.contains { $0.role == container }
      case .unlabeledNested(let role, let container):
        node.role == role && describesNothing(node) && ancestors.last { $0.role == container }.map(hasIdentifier) == true
      case .keyboardKey(let label):
        node.role == .button && node.label == label && ancestors.last { $0.role == .window }.map { isKeyboardWindow($0, ancestors: ancestors) } == true
      case .inside(let identifier): ancestors.contains { $0.identifier == identifier }
      case .label(let label): node.label == label
      }
    }
  }

  private static func isKeyboardWindow(_ window: UIElementNode, ancestors: [UIElementNode]) -> Bool {
    let firstWindow = ancestors.first { $0.role == .application }?.children.first { $0.role == .window }
    return window != firstWindow && holdsKeyboard(window)
  }

  private static func holdsKeyboard(_ node: UIElementNode) -> Bool {
    node.children.contains { $0.role == .keyboard || holdsKeyboard($0) }
  }

  private static func describesNothing(_ node: UIElementNode) -> Bool {
    [node.label, node.title].allSatisfy { $0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
  }
}
