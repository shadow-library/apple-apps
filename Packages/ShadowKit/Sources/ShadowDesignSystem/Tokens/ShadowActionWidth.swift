import SwiftUI

/// Caps a page's stacked primary actions: the readable width on a compact iPhone layout, a centred column on iPad, and the narrow width Mac pages use.
private struct ShadowActionWidth: ViewModifier {
  @Environment(\.horizontalSizeClass) private var horizontalSizeClass

  func body(content: Content) -> some View {
    content.frame(maxWidth: width)
  }

  private var width: CGFloat {
    if ShadowDensity.current == .compact { return ShadowMetrics.actionWidthMac }
    return horizontalSizeClass == .regular ? ShadowMetrics.actionWidthRegular : .infinity
  }
}

extension View {
  public func shadowActionWidth() -> some View {
    modifier(ShadowActionWidth())
  }
}
