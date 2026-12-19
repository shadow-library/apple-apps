import ShadowDesignSystem
import SwiftUI

struct SettingsDataSection: View {
  var body: some View {
    Section {
      Text("Your log is private by default. Nothing is published or compared with anyone.", tableName: "Settings")
        .shadowFont(.subheadline)
        .foregroundStyle(ShadowColor.textSecondary)
      DataSettingsRows()
    } header: {
      Text("Data and privacy", tableName: "Settings").foregroundStyle(ShadowColor.textSecondary)
    }
  }
}
