import FolioCore
import ShadowDesignSystem
import SwiftUI

struct PageTagsSheet: View {
  let page: PageID
  @Environment(FolioServices.self) private var services
  @Environment(\.dismiss) private var dismiss

  var body: some View {
    VStack(alignment: .leading, spacing: Spacing.space4) {
      PageTagsField(page: page, isAlwaysEditing: true)
      Text("Tags group pages from anywhere in your workspace.", tableName: "Workspace").shadowFont(.footnote).foregroundStyle(ShadowColor.textSecondary)
      Spacer(minLength: 0)
    }
    .frame(maxWidth: .infinity, minHeight: LibraryMetrics.sheetListHeight, alignment: .topLeading)
    .frame(width: LibraryMetrics.sheetWidth)
    .padding(.top, Spacing.space2)
    .shadowSheetHeader(
      Text("Tags", tableName: "Workspace"), subtitle: services.library.summary(of: page).map(PageWords.text),
      cancel: ShadowSheetCancel(Text("Done", tableName: "Workspace"), systemImage: "checkmark", identifier: LibraryAccessibilityID.tagsDone) { dismiss() }
    )
    .shadowSheetStyle(.partial)
  }
}
