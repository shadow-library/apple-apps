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
      .frame(maxWidth: .infinity, alignment: .top)
      #if os(macOS)
        .frame(width: Self.width)
      #endif
      .shadowSheetHeader(
        Text("Rename", tableName: "Workspace"),
        cancel: ShadowSheetCancel(Text("Cancel", tableName: "Workspace"), identifier: LibraryAccessibilityID.renameCancel) { dismiss() },
        confirm: ShadowSheetConfirm(Text("Rename", tableName: "Workspace"), isDisabled: !isLoaded || work.isBusy, identifier: LibraryAccessibilityID.renameConfirm, action: rename)
      )
      .shadowSheetStyle(.partial)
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
    work.run {
      await services.editors.flush(page)
      try await PageWrites(services.workspace).rename(page, to: title)
      dismiss()
    }
  }

  private static let width: CGFloat = 400
}

/// Shows and changes a page's icon; every choice is kept at once, as on the page itself.
struct PageIconSheet: View {
  let page: PageID
  @State private var icon: PageIcon?
  @State private var isLoaded = false
  @State private var work = SheetWork()
  @Environment(FolioServices.self) private var services
  @Environment(\.dismiss) private var dismiss

  var body: some View {
    Group {
      if isLoaded {
        IconPicker(selection: Binding(get: { icon }, set: choose))
      } else {
        ShadowLoading(Text("Loading", tableName: "Workspace"))
      }
    }
    .frame(minHeight: LibraryMetrics.sheetListHeight)
    .shadowSheetHeader(
      Text("Icon", tableName: "Workspace"), contentInsets: .none,
      cancel: ShadowSheetCancel(Text("Done", tableName: "Workspace"), systemImage: "checkmark", identifier: LibraryAccessibilityID.iconDone) { dismiss() }
    )
    .shadowSheetStyle(.partial)
    .failureAlert(work)
    .task {
      work.run {
        icon = try await services.workspace.read { try $0.page(page)?.icon }
        isLoaded = true
      }
    }
  }

  private func choose(_ chosen: PageIcon?) {
    let before = icon
    icon = chosen
    work.add {
      do {
        try await PageWrites(services.workspace).setIcon(chosen, of: page)
      } catch {
        icon = before
        throw error
      }
    }
  }
}
