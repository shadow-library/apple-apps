import ShadowDesignSystem
import SwiftUI

struct SettingsPlaceholderView: View {
  var body: some View {
    Text("Settings", tableName: "Settings")
      .font(.largeTitle)
      .foregroundStyle(ShadowColor.textPrimary)
      .padding(Spacing.space4)
      .frame(maxWidth: .infinity, maxHeight: .infinity)
      .background(ShadowColor.surfaceApp)
      .accessibilityIdentifier(SettingsAccessibilityID.placeholderTitle)
  }
}

#Preview {
  SettingsPlaceholderView()
}
