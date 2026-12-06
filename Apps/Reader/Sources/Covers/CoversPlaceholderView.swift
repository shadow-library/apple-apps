import ShadowDesignSystem
import SwiftUI

struct CoversPlaceholderView: View {
  var body: some View {
    Text("Covers", tableName: "Covers")
      .font(.largeTitle)
      .foregroundStyle(ShadowColor.textPrimary)
      .padding(Spacing.space4)
      .frame(maxWidth: .infinity, maxHeight: .infinity)
      .background(ShadowColor.surfaceApp)
      .accessibilityIdentifier(CoversAccessibilityID.placeholderTitle)
  }
}

#Preview {
  CoversPlaceholderView()
}
