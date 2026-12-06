import ShadowDesignSystem
import SwiftUI

struct ReaderPlaceholderView: View {
  var body: some View {
    Text("Reader", tableName: "Reader")
      .font(.largeTitle)
      .foregroundStyle(ShadowColor.textPrimary)
      .padding(Spacing.space4)
      .frame(maxWidth: .infinity, maxHeight: .infinity)
      .background(ShadowColor.surfaceApp)
      .accessibilityIdentifier(ReaderAccessibilityID.placeholderTitle)
  }
}

#Preview {
  ReaderPlaceholderView()
}
