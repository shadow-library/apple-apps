import NovelForgeCore
import ShadowDesignSystem
import SwiftUI

struct ImageRemoval {
  let record: ImageRecord
  /// The chapter whose text places the image.
  let chapter: Int?
}

extension View {
  func imageRemoval(_ removal: Binding<ImageRemoval?>, model: ImagesModel, removed: @escaping () -> Void = {}) -> some View {
    shadowAlert(
      Text("Remove this image?", tableName: "Images"), isPresented: Binding(get: { removal.wrappedValue != nil }, set: { if !$0 { removal.wrappedValue = nil } }),
      presenting: removal.wrappedValue
    ) { shown in
      Button(role: .destructive) {
        Task {
          await model.remove(shown.record)
          removed()
        }
      } label: {
        Text("Remove", tableName: "Images")
      }
      .shadowDestructiveDialogAction()
      .accessibilityIdentifier(ImagesAccessibilityID.removeConfirm)
      Button(role: .cancel) {
      } label: {
        Text("Cancel", tableName: "Images")
      }
      .shadowDialogCancelAction()
      .accessibilityIdentifier(ImagesAccessibilityID.removeCancel)
    } message: { shown in
      if let chapter = shown.chapter {
        Text("It is placed in the text of chapter \(chapter), which will say that it was removed. This can’t be undone.", tableName: "Images")
      } else {
        Text("This can’t be undone.", tableName: "Images")
      }
    }
  }
}
