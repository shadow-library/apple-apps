import NovelForgeCore
import ShadowDesignSystem
import SwiftUI

struct ExportOptionsSheet: View {
  @Bindable var model: ExportModel

  var body: some View {
    VStack(alignment: .leading, spacing: Spacing.space4) {
      if let options = model.options {
        Text(included(options))
          .shadowFont(.body)
          .foregroundStyle(ShadowColor.textPrimary)
          .fixedSize(horizontal: false, vertical: true)
          .accessibilityIdentifier(ExportAccessibilityID.optionsCount)
        if options.count.drafts > 0 {
          Toggle(isOn: includesDrafts) { Text("Include Drafts", tableName: "Export") }
            .accessibilityIdentifier(ExportAccessibilityID.optionsDrafts)
          if !options.includesDrafts {
            Text("\(options.count.drafts) drafts are left out.", tableName: "Export")
              .shadowFont(.footnote)
              .foregroundStyle(ShadowColor.textSecondary)
              .accessibilityIdentifier(ExportAccessibilityID.optionsLeftOut)
          }
        }
      }
    }
    .frame(maxWidth: .infinity, alignment: .leading)
    .padding(.vertical, Spacing.space4)
    .shadowFittedDetents()
    .shadowSheetHeader(
      title,
      cancel: ShadowSheetCancel(Text("Cancel", tableName: "Export"), isDisabled: model.isPreparing, identifier: ExportAccessibilityID.optionsCancel) {
        model.isShowingOptions = false
      },
      confirm: ShadowSheetConfirm(
        Text("Export", tableName: "Export"), isDisabled: model.isPreparing || (model.options?.chapters ?? 0) == 0, submitShortcut: true,
        identifier: ExportAccessibilityID.optionsConfirm
      ) {
        Task { await model.confirmOptions() }
      }
    )
    .shadowSheetStyle(.form)
    .interactiveDismissDisabled(model.isPreparing)
  }

  private var includesDrafts: Binding<Bool> {
    Binding(get: { model.options?.includesDrafts ?? true }, set: { model.options?.includesDrafts = $0 })
  }

  private var title: Text {
    model.options?.kind == .package ? Text("Export Reading Copy", tableName: "Export") : Text("Export Manuscript", tableName: "Export")
  }

  private func included(_ options: ExportModel.Options) -> LocalizedStringResource {
    let finals = String(localized: "\(options.count.finals) final chapters", table: "Export")
    let drafts = String(localized: "\(options.count.drafts) drafts", table: "Export")
    guard options.includesDrafts, options.count.drafts > 0 else { return LocalizedStringResource("The file will hold \(finals).", table: "Export") }
    guard options.count.finals > 0 else { return LocalizedStringResource("The file will hold \(drafts). No chapter is final yet.", table: "Export") }
    return LocalizedStringResource("The file will hold \(finals) and \(drafts).", table: "Export")
  }
}
