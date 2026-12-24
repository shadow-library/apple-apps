import SwiftUI

extension View {
  public func shadowSubtitle(_ subtitle: Text) -> some View {
    #if os(visionOS)
      self
    #elseif os(iOS)
      navigationSubtitle(subtitle)
        // The bar draws `navigationSubtitle` in the system grey whatever its text's color.
        .toolbar {
          ToolbarItem(placement: .subtitle) { ShadowSubtitle(text: subtitle) }
          ToolbarItem(placement: .largeSubtitle) { ShadowSubtitle(text: subtitle).frame(maxWidth: .infinity, alignment: .leading) }
        }
    #else
      navigationSubtitle(subtitle.foregroundStyle(ShadowColor.textSecondary))
    #endif
  }
}

#if os(iOS)
  private struct ShadowSubtitle: View {
    let text: Text

    var body: some View {
      text.shadowFont(.caption).foregroundStyle(ShadowColor.textSecondary)
    }
  }
#endif
