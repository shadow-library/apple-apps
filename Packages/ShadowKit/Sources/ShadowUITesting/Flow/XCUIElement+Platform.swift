import XCTest

extension XCUIElement {
  /// A tap on the Mac is not a click: it leaves a sidebar row unselected and can send the app to the background, so the Mac clicks.
  @MainActor
  public func tapOrClick() {
    #if os(macOS)
      click()
    #else
      tap()
    #endif
  }

  /// The Mac exposes the words of a static text, and of an element combining its children, as its value where the phone has them as its label.
  @MainActor
  public var displayedText: String {
    guard label.isEmpty, let value = value as? String else { return label }
    return value
  }

  /// A switch reads the string "1" on the phone and the number 1 on the Mac.
  @MainActor
  public var textValue: String? {
    switch value {
    case let text as String: text
    case let number as NSNumber: number.stringValue
    default: nil
    }
  }
}
