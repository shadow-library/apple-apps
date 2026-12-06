import ShadowDesignSystem
import SwiftUI

struct StoragePlaceholderView: View {
  var body: some View {
    Text("Storage", tableName: "Storage")
      .font(.largeTitle)
      .foregroundStyle(ShadowColor.textPrimary)
      .padding(Spacing.space4)
      .frame(maxWidth: .infinity, maxHeight: .infinity)
      .background(ShadowColor.surfaceApp)
      .accessibilityIdentifier(StorageAccessibilityID.placeholderTitle)
  }
}

#Preview {
  StoragePlaceholderView()
}
