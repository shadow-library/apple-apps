import ShadowDesignSystem
import SwiftUI

struct SettingsDataSection: View {
  var body: some View {
    Section {
      DataSettingsRows()
    } header: {
      Text("Data and privacy", tableName: "Settings").foregroundStyle(ShadowColor.textSecondary)
    }
  }
}
