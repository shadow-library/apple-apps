import ShadowDesignSystem
import SwiftUI

extension View {
  /// `shadowScreen(.root)` for a root whose search field is always shown: under that field the system lays a large title out only after the first scroll, so the
  /// title stands in the bar at its large size instead.
  func searchRootScreen() -> some View {
    scrollContentBackground(.hidden)
      .background(ShadowColor.surfaceApp)
      .scrollEdgeEffectStyle(.soft, for: .all)
      #if os(iOS)
        .toolbarTitleDisplayMode(.inlineLarge)
      #endif
  }
}
