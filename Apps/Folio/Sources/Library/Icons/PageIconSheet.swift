import FolioCore
import ShadowAppShell
import ShadowDesignSystem
import SwiftUI

/// Shows and changes a page's icon; every choice is kept at once, as on the page itself.
struct PageIconSheet: View {
  let page: PageID
  /// Empty for a page without an icon, or one that is gone.
  @State private var icon = ReadObserver<Kept<PageIcon>>()
  @State private var attempt = 0
  @State private var work = SheetWork()
  @Environment(FolioServices.self) private var services
  @Environment(\.dismiss) private var dismiss

  var body: some View {
    Group {
      switch icon.state {
      case .loading: ShadowLoading(Text("Loading", tableName: "Workspace"))
      case .failed(let failure): LibraryFailure(failure: failure, identifier: LibraryAccessibilityID.iconRetry) { attempt += 1 }
      case .loaded(let icon): IconPicker(selection: Binding(get: { icon.value }, set: choose), isNewer: icon.isUnknown)
      }
    }
    .frame(minHeight: LibraryMetrics.sheetListHeight)
    .shadowSheetHeader(
      Text("Icon", tableName: "Workspace"), contentInsets: .none,
      cancel: ShadowSheetCancel(Text("Done", tableName: "Workspace"), systemImage: "checkmark", identifier: LibraryAccessibilityID.iconDone) { dismiss() }
    )
    .shadowSheetStyle(.partial)
    .failureAlert(work)
    .task(id: attempt) { await icon.run { [page] in services.workspace.observe([.page]) { try $0.page(page)?.keptIcon ?? Kept(nil) } } }
  }

  private func choose(_ chosen: PageIcon?) { work.add { try await PageWrites(services.workspace).setIcon(chosen, of: page) } }
}
