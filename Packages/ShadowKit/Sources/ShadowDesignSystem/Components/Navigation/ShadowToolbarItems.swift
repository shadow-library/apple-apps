import SwiftUI

private struct ShadowToolbarProminentStyle: PrimitiveButtonStyle {
  func makeBody(configuration: Configuration) -> some View {
    #if os(visionOS)
      ShadowProminentButton(configuration: configuration).buttonStyle(.borderedProminent)
    #else
      ShadowProminentButton(configuration: configuration).buttonStyle(.glassProminent)
    #endif
  }
}

extension View {
  public func shadowBarItem() -> some View {
    tint(ShadowColor.textPrimary)
  }

  public func shadowToolbarProminent() -> some View {
    buttonStyle(ShadowToolbarProminentStyle())
  }
}
