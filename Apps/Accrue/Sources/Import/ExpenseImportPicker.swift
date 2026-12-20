import SwiftUI
import UniformTypeIdentifiers

extension View {
  func expenseImportPicker(_ model: ExpenseImportModel) -> some View {
    modifier(ExpenseImportPicker(model: model))
  }
}

private struct ExpenseImportPicker: ViewModifier {
  @Bindable var model: ExpenseImportModel

  func body(content: Content) -> some View {
    #if DEBUG
      if AccrueUITestMode.current != nil {
        content.onChange(of: model.isPicking) { _, isPicking in
          guard isPicking else { return }
          model.isPicking = false
          Task { await model.picked(await AccrueUITestImportSource.file(for: model.context)) }
        }
      } else {
        picker(content)
      }
    #else
      picker(content)
    #endif
  }

  private func picker(_ content: Content) -> some View {
    content.fileImporter(isPresented: $model.isPicking, allowedContentTypes: [.json]) { result in Task { await model.picked(result) } }
  }
}
