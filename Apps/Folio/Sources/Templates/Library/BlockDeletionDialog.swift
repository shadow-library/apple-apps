import ShadowDesignSystem
import SwiftUI

/// Asks before a reusable block that pages show is deleted, wherever it is deleted from.
struct BlockDeletionDialog<Block>: ViewModifier {
  @Binding var block: Block?
  let useCount: Int
  let confirmIdentifier: String
  let cancelIdentifier: String
  let delete: (Block) -> Void

  func body(content: Content) -> some View {
    content.confirmationDialog(
      Text("Delete this reusable block?", tableName: "Templates"), isPresented: Binding(get: { block != nil }, set: { if !$0 { block = nil } }), titleVisibility: .visible,
      presenting: block
    ) { block in
      Button(role: .destructive) {
        delete(block)
      } label: {
        Text("Delete Reusable Block", tableName: "Templates")
      }
      .shadowDestructiveDialogAction()
      .accessibilityIdentifier(confirmIdentifier)
      Button(role: .cancel) {
      } label: {
        Text("Cancel", tableName: "Templates")
      }
      .shadowDialogCancelAction()
      .accessibilityIdentifier(cancelIdentifier)
    } message: { _ in
      Text("\(useCount) pages show it. They keep a copy of their own once it is deleted for good.", tableName: "Templates")
    }
  }
}
