import SwiftUI

public enum ShadowBottomAccessory {
  public static let accessibilityIdentifier = "shadow-bottom-accessory"
}

extension View {
  /// Marks a tab bar accessory's content: the accessory floats over the screen, and UI automation has to know what it covers.
  public func shadowBottomAccessory() -> some View {
    accessibilityElement(children: .contain).accessibilityIdentifier(ShadowBottomAccessory.accessibilityIdentifier)
  }
}
