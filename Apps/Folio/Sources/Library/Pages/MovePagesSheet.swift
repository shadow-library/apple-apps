import FolioCore
import ShadowAppShell
import ShadowDesignSystem
import SwiftUI

struct MovePagesSheet: View {
  let pages: [PageID]
  @Environment(FolioServices.self) private var services
  @Environment(FolioWindowModel.self) private var window
  @Environment(\.dismiss) private var dismiss
  @State private var records = ReadObserver<[PageRecord]>()
  @State private var attempt = 0
  @State private var chosen: PageContainer?
  @State private var isSettled = true
  @State private var work = SheetWork()

  var body: some View {
    content
      .frame(maxWidth: .infinity, minHeight: LibraryMetrics.sheetListHeight)
      .shadowSheetHeader(
        title, subtitle: subtitle, contentInsets: .none,
        cancel: ShadowSheetCancel(Text("Cancel", tableName: "Workspace"), identifier: LibraryAccessibilityID.moveCancel) { dismiss() },
        confirm: ShadowSheetConfirm(Text("Move", tableName: "Workspace"), isDisabled: !canMove, identifier: LibraryAccessibilityID.moveConfirm, action: move)
      )
      .shadowSheetStyle(.form)
      .failureAlert(work)
      .task(id: attempt) {
        await records.run { [pages] in services.workspace.observe([.page]) { reads in try pages.compactMap { try reads.page($0) } } }
      }
  }

  @ViewBuilder
  private var content: some View {
    switch records.state {
    case .loading: ShadowLoading(Text("Loading", tableName: "Workspace"))
    case .failed(let failure): LibraryFailure(failure: failure, identifier: LibraryAccessibilityID.moveRetry) { attempt += 1 }
    case .loaded:
      PagePicker(selection: Binding(get: { destination }, set: { chosen = $0 }), excluding: Set(pages), places: places, isSettled: $isSettled, onReturn: move)
    }
  }

  private var title: Text { pages.count == 1 ? Text("Move Page", tableName: "Workspace") : Text("Move \(pages.count) Pages", tableName: "Workspace") }

  private var subtitle: Text? {
    guard pages.count == 1, let page = records.state.value?.first else { return nil }
    return Text(verbatim: PageWords.title(page.title))
  }

  /// Where the pages are now.
  private var homes: Set<PageContainer> { Set((records.state.value ?? []).map(\.place.container)) }
  private var destination: PageContainer { chosen ?? (homes.count == 1 ? homes.first : nil) ?? .workspace }
  private var canMove: Bool { records.state.value?.isEmpty == false && homes != [destination] && isSettled && !work.isBusy }

  private var places: PickerPlaces {
    let kinds = (records.state.value ?? []).map(\.variant.known)
    if kinds.contains(.folder) { return .folders }
    return kinds.contains(.database) ? .pages : .pagesAndDatabases
  }

  private func move() {
    guard canMove else { return }
    work.finish {
      try await PageActions(services: services, window: window).moving(pages, to: destination)
      dismiss()
    }
  }
}
