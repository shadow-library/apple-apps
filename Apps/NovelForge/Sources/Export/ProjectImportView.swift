import ShadowAppShell
import SwiftUI
import UniformTypeIdentifiers

extension View {
  func projectImporter(_ model: ProjectImportModel, imported: @escaping (UUID) -> Void) -> some View {
    modifier(ProjectImporter(model: model, imported: imported))
  }
}

private struct ProjectImporter: ViewModifier {
  @Bindable var model: ProjectImportModel
  let imported: (UUID) -> Void

  func body(content: Content) -> some View {
    content
      .fileImporter(isPresented: $model.isChoosing, allowedContentTypes: [ExportDocument.projectArchive, .zip]) { result in
        guard case .success(let url) = result else { return }
        Task { await model.choose(url) }
      }
      .confirmationDialog(
        Text("Import this project?", tableName: "Export"), isPresented: Binding(get: { model.preview != nil }, set: { if !$0 { model.cancel() } }), titleVisibility: .visible,
        presenting: model.preview
      ) { preview in
        Button {
          Task {
            guard let novel = await model.confirm() else { return }
            imported(novel)
          }
        } label: {
          Text("Import", tableName: "Export")
        }
        .accessibilityIdentifier(ExportAccessibilityID.importConfirm)
        Button(role: .cancel) {
          model.cancel()
        } label: {
          Text("Cancel", tableName: "Export")
        }
        .accessibilityIdentifier(ExportAccessibilityID.importCancel)
      } message: { preview in
        Text(summary(of: preview))
      }
      .alert(
        Text(verbatim: model.failure?.headline ?? ""), isPresented: Binding(get: { model.failure != nil }, set: { if !$0 { model.dismissFailure() } }), presenting: model.failure
      ) { _ in
        Button {
          model.dismissFailure()
        } label: {
          Text("OK", tableName: "Export")
        }
        .accessibilityIdentifier(ExportAccessibilityID.importAlertOK)
      } message: { failure in
        if let detail = failure.detail { Text(verbatim: detail) }
      }
  }

  private func summary(of preview: ProjectImportModel.Preview) -> LocalizedStringResource {
    if preview.missingImages > 0 {
      return LocalizedStringResource(
        "“\(preview.title)” has \(preview.chapters) final chapters, \(preview.characters) story bible entries and \(preview.images) images. \(preview.missingImages) images weren’t on the device that saved it.",
        table: "Export")
    }
    return LocalizedStringResource(
      "“\(preview.title)” has \(preview.chapters) final chapters, \(preview.characters) story bible entries and \(preview.images) images. It is added to your library.",
      table: "Export")
  }
}
