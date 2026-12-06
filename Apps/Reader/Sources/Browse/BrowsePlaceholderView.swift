import ShadowDesignSystem
import SwiftUI

struct BrowsePlaceholderView: View {
  var body: some View {
    Text("Browse", tableName: "Browse")
      .font(.largeTitle)
      .foregroundStyle(ShadowColor.textPrimary)
      .padding(Spacing.space4)
      .frame(maxWidth: .infinity, maxHeight: .infinity)
      .background(ShadowColor.surfaceApp)
      .accessibilityIdentifier(BrowseAccessibilityID.placeholderTitle)
  }
}

#Preview {
  BrowsePlaceholderView()
}
