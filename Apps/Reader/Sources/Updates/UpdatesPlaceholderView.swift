import ShadowDesignSystem
import SwiftUI

struct UpdatesPlaceholderView: View {
  var body: some View {
    Text("Updates", tableName: "Updates")
      .font(.largeTitle)
      .foregroundStyle(ShadowColor.textPrimary)
      .padding(Spacing.space4)
      .frame(maxWidth: .infinity, maxHeight: .infinity)
      .background(ShadowColor.surfaceApp)
      .accessibilityIdentifier(UpdatesAccessibilityID.placeholderTitle)
  }
}

#Preview {
  UpdatesPlaceholderView()
}
