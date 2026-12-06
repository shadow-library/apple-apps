import ShadowDesignSystem
import SwiftUI

struct ImportPlaceholderView: View {
  var body: some View {
    Text("Import", tableName: "Import")
      .font(.largeTitle)
      .foregroundStyle(ShadowColor.textPrimary)
      .padding(Spacing.space4)
      .frame(maxWidth: .infinity, maxHeight: .infinity)
      .background(ShadowColor.surfaceApp)
      .accessibilityIdentifier(ImportAccessibilityID.placeholderTitle)
  }
}

#Preview {
  ImportPlaceholderView()
}
