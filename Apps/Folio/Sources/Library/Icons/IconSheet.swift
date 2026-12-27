import FolioCore
import ShadowAppShell
import ShadowDesignSystem
import SwiftUI

/// Shows and changes the icon of a page or of the workspace; every choice is kept at once, as on the page itself.
struct IconSheet: View {
  enum Owner: Hashable {
    case page(PageID)
    case workspace
  }

  let owner: Owner
  /// Empty for an owner without an icon, or one that is gone.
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
    .frame(width: LibraryMetrics.sheetWidth, height: LibraryMetrics.sheetPickerHeight)
    .shadowSheetHeader(
      Text("Icon", tableName: "Workspace"), contentInsets: .none,
      cancel: ShadowSheetCancel(Text("Done", tableName: "Workspace"), systemImage: "checkmark", identifier: LibraryAccessibilityID.iconDone) { dismiss() }
    )
    .shadowSheetStyle(.partial)
    .failureAlert(work)
    .task(id: attempt) { await icon.run { observe() } }
  }

  private func observe() -> AsyncThrowingStream<Kept<PageIcon>, any Error> {
    switch owner {
    case .page(let page): services.workspace.observe([.page]) { try $0.page(page)?.keptIcon ?? Kept(nil) }
    case .workspace: services.workspace.observe([.settings]) { try $0.settings().keptIcon }
    }
  }

  private func choose(_ chosen: PageIcon?) {
    work.add {
      switch owner {
      case .page(let page): try await PageWrites(services.workspace).setIcon(chosen, of: page)
      case .workspace: try await WorkspaceSettings(services.workspace).setIcon(chosen)
      }
    }
  }
}
