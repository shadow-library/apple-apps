import FolioCore
import ShadowDesignSystem
import SwiftUI

struct RenamePageSheet: View {
  let page: PageID
  @State private var title = ""
  @State private var isLoaded = false
  @State private var work = SheetWork()
  @FocusState private var isFocused: Bool
  @Environment(FolioServices.self) private var services
  @Environment(\.dismiss) private var dismiss

  var body: some View {
    TextField(text: $title) { Text("Title", tableName: "Workspace") }
      .focused($isFocused)
      .submitLabel(.done)
      .onSubmit(rename)
      .shadowField(isFocused: isFocused, identifier: LibraryAccessibilityID.renameTitle)
      .fieldsSheet()
      .shadowSheetHeader(
        Text("Rename", tableName: "Workspace"),
        cancel: ShadowSheetCancel(Text("Cancel", tableName: "Workspace"), identifier: LibraryAccessibilityID.renameCancel) { dismiss() },
        confirm: ShadowSheetConfirm(Text("Rename", tableName: "Workspace"), isDisabled: !isLoaded || work.isBusy, identifier: LibraryAccessibilityID.renameConfirm, action: rename)
      )
      .shadowSheetStyle(LibraryMetrics.fieldsSheetStyle)
      .failureAlert(work)
      .onAppear {
        // The words are there before the focus, which selects them on a Mac.
        if let known = services.library.summary(of: page) { load(known.title) }
        isFocused = true
      }
      .task {
        guard !isLoaded else { return }
        work.run { load(try await services.workspace.read { try $0.page(page)?.title } ?? "") }
      }
  }

  private func load(_ title: String) {
    self.title = title
    isLoaded = true
  }

  private func rename() {
    guard isLoaded else { return }
    work.finish {
      await services.editors.flush(page)
      try await PageWrites(services.workspace).rename(page, to: title)
      dismiss()
    }
  }
}
