import SwiftUI

extension Text {
  /// For a text field's `prompt:`. The system draws a placeholder at under 2:1, and a field's style cannot reach it.
  public func shadowPrompt() -> Text {
    foregroundStyle(ShadowColor.textPlaceholder)
  }
}
