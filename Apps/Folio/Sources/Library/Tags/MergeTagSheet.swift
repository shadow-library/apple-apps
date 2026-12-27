import FolioCore
import ShadowDesignSystem
import SwiftUI

/// The tag that takes over the pages of another one.
struct MergeTagSheet: View {
  let tag: TagRecord
  let editing: TagEditing
  @State private var chosen: TagID?
  @Environment(\.dismiss) private var dismiss

  var body: some View {
    let others = (editing.services.library.tags?.items ?? []).filter { $0.id != tag.id }
    List(selection: $chosen) {
      Section {
        ForEach(others) { item in
          TagRowLabel(tag: item.tag, pageCount: item.pageCount).tag(item.id).accessibilityIdentifier(LibraryAccessibilityID.mergeTagRow(item.id))
        }
      }
      // A list's footer is one line high on the Mac.
      Section {
        ShadowSectionFooter(Text("The pages tagged “\(tag.name)” get the tag you choose, and “\(tag.name)” is deleted.", tableName: "Workspace"))
          .listRowBackground(Color.clear)
          .listRowSeparator(.hidden)
      }
    }
    .shadowListStyle(.grouped)
    .shadowSheetHeader(
      Text("Merge “\(tag.name)” Into", tableName: "Workspace"), contentInsets: .none,
      cancel: ShadowSheetCancel(Text("Cancel", tableName: "Workspace"), identifier: LibraryAccessibilityID.mergeSheetCancel) { dismiss() },
      confirm: ShadowSheetConfirm(Text("Merge", tableName: "Workspace"), isDisabled: chosen == nil, identifier: LibraryAccessibilityID.mergeSheetConfirm) {
        guard let other = others.first(where: { $0.id == chosen }) else { return }
        dismiss()
        editing.merge(tag, into: other.tag)
      }
    )
    .shadowSheetStyle(.form)
    .frame(minHeight: LibraryMetrics.sheetListHeight)
  }
}
