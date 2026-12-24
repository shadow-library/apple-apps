import FolioCore
import ShadowDesignSystem
import SwiftUI

struct MovePagesSheet: View {
  let pages: [PageID]
  @Environment(FolioServices.self) private var services
  @Environment(FolioWindowModel.self) private var window
  @Environment(\.dismiss) private var dismiss
  @State private var destination = PageContainer.workspace
  /// Where the pages are now; nil until it is read.
  @State private var homes: Set<PageContainer>?
  @State private var moved: [PageSummary] = []
  @State private var work = SheetWork()

  var body: some View {
    Group {
      if homes != nil {
        PagePicker(selection: $destination, excluding: Set(pages), places: places)
      } else {
        ShadowLoading(Text("Loading", tableName: "Workspace"))
      }
    }
    .frame(minHeight: LibraryMetrics.sheetListHeight)
    .shadowSheetHeader(
      title, subtitle: moved.count == 1 ? moved.first.map(PageWords.text) : nil,
      cancel: ShadowSheetCancel(Text("Cancel", tableName: "Workspace"), identifier: LibraryAccessibilityID.moveCancel) { dismiss() },
      confirm: ShadowSheetConfirm(
        Text("Move", tableName: "Workspace"), isDisabled: work.isBusy || homes.map { $0 == [destination] } ?? true, identifier: LibraryAccessibilityID.moveConfirm, action: move)
    )
    .shadowSheetStyle(.form)
    .failureAlert(work)
    .task { load() }
  }

  private var title: Text { pages.count == 1 ? Text("Move Page", tableName: "Workspace") : Text("Move \(pages.count) Pages", tableName: "Workspace") }

  private var places: PagePlaces {
    if moved.contains(where: { $0.variant.known == .folder }) { return .folders }
    return moved.contains { $0.variant.known == .database } ? .pages : .pagesAndDatabases
  }

  private func load() {
    work.run {
      let records = try await services.workspace.read { reads in try pages.compactMap { try reads.page($0) } }
      let containers = Set(records.map(\.place.container))
      moved = records.map(PageSummary.init)
      if containers.count == 1, let only = containers.first { destination = only }
      homes = containers
    }
  }

  private func move() {
    work.run {
      try await PageActions(services: services, window: window).moving(pages, to: destination)
      dismiss()
    }
  }
}
