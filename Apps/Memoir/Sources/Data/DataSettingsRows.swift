import ShadowDesignSystem
import SwiftUI

struct DataSettingsRows: View {
  var body: some View {
    NavigationLink(value: MemoirRoute.settings(.export)) {
      row(
        Text("Export Your Data", tableName: "Data"),
        help: Text("Everything you have logged, health data included, in formats you can open without this app.", tableName: "Data"))
    }
    .accessibilityLabel(Text("Export Your Data", tableName: "Data"))
    .accessibilityHint(Text("Everything you have logged, health data included, in formats you can open without this app.", tableName: "Data"))
    .accessibilityAddTraits(.isButton)
    .accessibilityIdentifier(DataAccessibilityID.settingsExport)
    NavigationLink(value: MemoirRoute.settings(.deleteVault)) {
      row(
        Text("Delete Your Data", tableName: "Data"),
        help: Text("Erases everything on this device and turns sync off. It cannot be stopped or undone.", tableName: "Data"))
    }
    .accessibilityLabel(Text("Delete Your Data", tableName: "Data"))
    .accessibilityHint(Text("Erases everything on this device and turns sync off. It cannot be stopped or undone.", tableName: "Data"))
    .accessibilityAddTraits(.isButton)
    .accessibilityIdentifier(DataAccessibilityID.settingsDelete)
  }

  private func row(_ label: Text, help: Text) -> some View {
    VStack(alignment: .leading, spacing: Spacing.space1) {
      label
      help.shadowFont(.footnote).foregroundStyle(ShadowColor.textSecondary)
    }
  }
}
