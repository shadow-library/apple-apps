import ShadowDesignSystem
import SwiftUI

struct LibraryPlaceholderView: View {
  var body: some View {
    Text("Library", tableName: "Library")
      .font(.largeTitle)
      .foregroundStyle(ShadowColor.textPrimary)
      .padding(Spacing.space4)
      .frame(maxWidth: .infinity, maxHeight: .infinity)
      .background(ShadowColor.surfaceApp)
      .accessibilityIdentifier(LibraryAccessibilityID.placeholderTitle)
  }
}

#Preview {
  LibraryPlaceholderView()
}
