import ShadowAppShell
import ShadowDesignSystem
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
    source(content)
      .shadowAlert(
        Text("Import this project?", tableName: "Export"), isPresented: Binding(get: { model.preview != nil }, set: { if !$0 { model.dialogClosed() } }), presenting: model.preview
      ) { preview in
        Button {
          Task {
            guard let novel = await model.confirm(preview) else { return }
            imported(novel)
          }
        } label: {
          Text("Import", tableName: "Export")
        }
        .shadowDialogDefaultAction()
        .accessibilityIdentifier(ExportAccessibilityID.importConfirm)
        Button(role: .cancel) {
          model.cancel(preview)
        } label: {
          Text("Cancel", tableName: "Export")
        }
        .accessibilityIdentifier(ExportAccessibilityID.importCancel)
      } message: { preview in
        Text(summary(of: preview))
      }
      .shadowAlert(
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

  @ViewBuilder
  private func source(_ content: Content) -> some View {
    #if DEBUG
      if NovelForgeUITestMode.current != nil {
        content.onChange(of: model.isChoosing) { _, isChoosing in
          guard isChoosing else { return }
          model.isChoosing = false
          Task { await choose(NovelForgeUITestImportSource.file()) }
        }
      } else {
        picker(content)
      }
    #else
      picker(content)
    #endif
  }

  private func picker(_ content: Content) -> some View {
    content.fileImporter(isPresented: $model.isChoosing, allowedContentTypes: [ExportDocument.projectArchive, .zip]) { result in
      Task { await choose(result) }
    }
  }

  private func choose(_ result: Result<URL, any Error>) async {
    guard case .success(let url) = result else { return }
    await model.choose(url)
  }

  private func summary(of preview: ProjectImportModel.Preview) -> LocalizedStringResource {
    let holds = [
      String(localized: "\(preview.chapters) final chapters", table: "Export"), String(localized: "\(preview.drafts) drafts", table: "Export"),
      String(localized: "\(preview.entries) Story Bible entries", table: "Export"), String(localized: "\(preview.images) images", table: "Export"),
    ].formatted(.list(type: .and))
    guard preview.missingImages > 0 else {
      return LocalizedStringResource("“\(preview.title)” has \(holds). It is added to your library.", table: "Export")
    }
    let missing = String(localized: "\(preview.missingImages) images", table: "Export")
    return LocalizedStringResource("“\(preview.title)” has \(holds). Not on the device that saved it: \(missing). It is added to your library.", table: "Export")
  }
}
