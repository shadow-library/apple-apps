import SwiftUI

/// For a button that can be dragged. On the Mac a button keeps the press to itself and no drag begins, so the click is read above it there. The button is still what the
/// keyboard and VoiceOver press.
struct DragSourceButtonStyle<Look: View>: PrimitiveButtonStyle {
  /// Gives the button the style it has otherwise.
  @ViewBuilder let look: (Button<PrimitiveButtonStyleConfiguration.Label>) -> Look

  func makeBody(configuration: Configuration) -> some View {
    look(Button(configuration))
      #if os(macOS)
        .overlay { Color.clear.contentShape(Rectangle()).onTapGesture { configuration.trigger() }.accessibilityHidden(true) }
      #endif
  }
}
