import ShadowDesignSystem
import SwiftUI

/// A button that shows only a symbol, with its words for VoiceOver and the pointer, and a target as large as the platform asks for.
struct IconButton: View {
  let title: Text
  let systemImage: String
  let identifier: String
  var role: ButtonRole?
  let action: () -> Void

  var body: some View {
    Button(role: role, action: action) {
      Label {
        title
      } icon: {
        Image(systemName: systemImage)
      }
      .labelStyle(.iconOnly)
      .frame(minWidth: Self.side, minHeight: Self.side)
      .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .help(title)
    .accessibilityIdentifier(identifier)
  }

  static var side: CGFloat { ShadowDensity.current == .touch ? ShadowMetrics.tapTarget : ShadowMetrics.rowMac }
}
