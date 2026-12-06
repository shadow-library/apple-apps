import ShadowDesignSystem
import SwiftUI

struct SearchPlaceholderView: View {
  var body: some View {
    Text("Search", tableName: "Search")
      .font(.largeTitle)
      .foregroundStyle(ShadowColor.textPrimary)
      .padding(Spacing.space4)
      .frame(maxWidth: .infinity, maxHeight: .infinity)
      .background(ShadowColor.surfaceApp)
      .accessibilityIdentifier(SearchAccessibilityID.placeholderTitle)
  }
}

#Preview {
  SearchPlaceholderView()
}
