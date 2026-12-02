import SwiftUI
import UniformTypeIdentifiers

extension View {
  func restoreArchivePicker(_ model: RestoreModel) -> some View {
    modifier(RestoreArchivePicker(model: model))
  }
}

private struct RestoreArchivePicker: ViewModifier {
  @Bindable var model: RestoreModel

  func body(content: Content) -> some View {
    #if DEBUG
      if MemoirUITestMode.current != nil {
        content.onChange(of: model.isPicking) { _, isPicking in
          guard isPicking else { return }
          model.isPicking = false
          Task { await model.picked(await MemoirUITestRestoreSource.archive(appVersion: SettingsCopy.version())) }
        }
      } else {
        picker(content)
      }
    #else
      picker(content)
    #endif
  }

  private func picker(_ content: Content) -> some View {
    content.fileImporter(isPresented: $model.isPicking, allowedContentTypes: [.zip]) { result in Task { await model.picked(result) } }
  }
}
