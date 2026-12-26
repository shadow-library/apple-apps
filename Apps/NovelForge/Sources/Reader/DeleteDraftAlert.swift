import ShadowDesignSystem
import SwiftUI

extension View {
  func deleteDraftAlert(_ chapter: Binding<Int?>, delete: @escaping (Int) -> Void) -> some View {
    shadowAlert(
      Text("Delete this draft?", tableName: "Reader"), isPresented: Binding(get: { chapter.wrappedValue != nil }, set: { if !$0 { chapter.wrappedValue = nil } }),
      presenting: chapter.wrappedValue
    ) { number in
      Button(role: .destructive) {
        delete(number)
      } label: {
        Text("Delete Draft", tableName: "Reader")
      }
      .shadowDestructiveDialogAction()
      .accessibilityIdentifier(ChapterAccessibilityID.deleteDraftConfirm)
      Button(role: .cancel) {
      } label: {
        Text("Cancel", tableName: "Reader")
      }
      .shadowDialogCancelAction()
      .accessibilityIdentifier(ChapterAccessibilityID.deleteDraftCancel)
    } message: { number in
      Text("Chapter \(number) goes back to not started, and any plan for it stays. If you start it again, its earlier text is in Versions.", tableName: "Reader")
    }
  }
}
