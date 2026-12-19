import ShadowDesignSystem
import SwiftUI

extension View {
  /// A Mac list draws a section footer like a header: bold and cut to one line.
  func listFooter() -> some View {
    shadowFont(.footnote)
      .fontWeight(.regular)
      .foregroundStyle(ShadowColor.textSecondary)
      .lineLimit(nil)
      .fixedSize(horizontal: false, vertical: true)
  }
}
