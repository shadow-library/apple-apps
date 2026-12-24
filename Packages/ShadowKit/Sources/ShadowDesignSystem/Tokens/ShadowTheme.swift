import SwiftUI

nonisolated enum ShadowTheme {
  /// Touch controls set their tint as text; the Mac fills its default buttons with it.
  static var tint: ShadowColorToken { tint(for: .current) }

  static func tint(for density: ShadowDensity) -> ShadowColorToken { density == .touch ? .accentText : .accent }
}

extension View {
  public func shadowTheme() -> some View {
    tint(ShadowTheme.tint.color)
  }
}
