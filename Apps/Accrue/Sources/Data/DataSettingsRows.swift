import ShadowDesignSystem
import SwiftUI

struct DataSettingsRows: View {
  var body: some View {
    NavigationLink(value: AccrueRoute.settings(.importExpenses)) {
      row(
        Text("Import Expenses", tableName: "Data"),
        help: Text("Bring in expenses from a file an AI agent makes from your bank statements.", tableName: "Data"))
    }
    .accessibilityLabel(Text("Import Expenses", tableName: "Data"))
    .accessibilityHint(Text("Bring in expenses from a file an AI agent makes from your bank statements.", tableName: "Data"))
    .accessibilityAddTraits(.isButton)
    .accessibilityIdentifier(DataAccessibilityID.settingsImport)
    NavigationLink(value: AccrueRoute.settings(.export)) {
      row(
        Text("Export Your Data", tableName: "Data"),
        help: Text("Everything you have logged, in formats you can open without this app.", tableName: "Data"))
    }
    .accessibilityLabel(Text("Export Your Data", tableName: "Data"))
    .accessibilityHint(Text("Everything you have logged, in formats you can open without this app.", tableName: "Data"))
    .accessibilityAddTraits(.isButton)
    .accessibilityIdentifier(DataAccessibilityID.settingsExport)
    NavigationLink(value: AccrueRoute.settings(.deleteVault)) {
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
