import FolioCore
import ShadowDesignSystem
import SwiftUI

/// What was imported, what was not, and the way back.
struct ImportDone: View {
  let result: ImportResult
  let findings: [ImportFinding]
  let undo: () -> Void
  let isUndoing: Bool

  var body: some View {
    List {
      Section {
        VStack(spacing: Spacing.space3) {
          ShadowSymbolTile(systemImage: "checkmark", size: .large)
          Text("Import complete", tableName: "Import").shadowFont(.title3).foregroundStyle(ShadowColor.textPrimary).accessibilityAddTraits(.isHeader)
          Text(verbatim: ImportWords.summary(of: result.totals)).shadowFont(.body).foregroundStyle(ShadowColor.textSecondary)
        }
        .multilineTextAlignment(.center)
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity)
        .padding(.vertical, Spacing.space3)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier(ImportAccessibilityID.doneSummary)
        .listRowSeparator(.hidden)
        Button(action: undo) { Text("Undo Import", tableName: "Import") }
          .buttonStyle(.shadowBordered)
          .disabled(isUndoing)
          .frame(maxWidth: .infinity)
          .accessibilityIdentifier(ImportAccessibilityID.undo)
          .listRowSeparator(.hidden)
      }
      ImportFindingsSections(findings: findings, missing: result.missing)
    }
    .shadowListStyle(.grouped)
  }
}
