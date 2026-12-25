import NovelForgeCore
import ShadowDesignSystem
import SwiftUI

struct DeleteNovelAlert: ViewModifier {
  @Bindable var library: LibraryModel
  @Environment(ChatRuntimes.self) private var chats
  @Environment(JobRuntimes.self) private var jobs

  func body(content: Content) -> some View {
    content.shadowAlert(
      Text("Delete this novel?", tableName: "Library"), isPresented: Binding(get: { library.deleting != nil }, set: { if !$0 { library.deleting = nil } }),
      presenting: library.deleting
    ) { novel in
      Button(role: .destructive) {
        Task { await delete(novel.id) }
      } label: {
        Text("Delete Novel", tableName: "Library")
      }
      .shadowDestructiveDialogAction()
      .accessibilityIdentifier(LibraryAccessibilityID.deleteNovelConfirm)
      Button(role: .cancel) {
      } label: {
        Text("Cancel", tableName: "Library")
      }
      .shadowDialogCancelAction()
      .accessibilityIdentifier(LibraryAccessibilityID.deleteNovelCancel)
    } message: { novel in
      Text(
        "“\(novel.displayTitle)” is deleted with its chapters, Story Bible, chats and images, on every device that syncs this library. You can’t undo this or import an exported project of it into this library again.",
        tableName: "Library")
    }
  }

  private func delete(_ novel: UUID) async {
    await library.delete(novel) {
      await chats.stopWork(on: novel)
      await jobs.active?.stopWork(on: novel)
    }
    await jobs.active?.novelDeleted()
  }
}
