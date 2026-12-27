import FolioCore
import Foundation
import ShadowAppShell
import ShadowDesignSystem
import SwiftUI

struct TagScreen: View {
  let tag: TagID
  @Environment(FolioServices.self) private var services
  @Environment(FolioWindowModel.self) private var window

  var body: some View { TaggedPagesList(tag: tag, services: services, window: window) }
}

nonisolated enum PageSort: String, CaseIterable {
  case newest, oldest, title

  var name: LocalizedStringResource {
    switch self {
    case .newest: LocalizedStringResource("Newest First", table: "Workspace")
    case .oldest: LocalizedStringResource("Oldest First", table: "Workspace")
    case .title: LocalizedStringResource("Title", table: "Workspace")
    }
  }

  func sorted(_ pages: [RecentPage]) -> [RecentPage] {
    switch self {
    case .newest: pages
    case .oldest: pages.reversed()
    case .title: pages.sorted { PageWords.title($0.page).localizedStandardCompare(PageWords.title($1.page)) == .orderedAscending }
    }
  }
}

private struct TaggedPagesList: View {
  let tag: TagID
  let services: FolioServices
  let window: FolioWindowModel
  @State private var pages = ReadObserver<TaggedPages>()
  @State private var attempt = 0
  @State private var editing: TagEditing
  @AppStorage private var sort: String

  init(tag: TagID, services: FolioServices, window: FolioWindowModel) {
    self.tag = tag
    self.services = services
    self.window = window
    _editing = State(initialValue: TagEditing(services: services, window: window))
    _sort = AppStorage(wrappedValue: PageSort.newest.rawValue, "com.shadow.apps.folio.tag.sort", store: services.defaults)
  }

  var body: some View {
    let record = pages.state.value?.tag
    content
      .frame(maxWidth: .infinity, maxHeight: .infinity)
      .navigationTitle(record.map { Text(verbatim: $0.name) } ?? Text("Tag", tableName: "Workspace"))
      .toolbar {
        if let record {
          ToolbarItem { sortMenu.shadowBarItem() }
          ToolbarItem {
            Menu {
              TagActionsMenu(tag: record, editing: editing).shadowMenuContent()
            } label: {
              Label(title: { Text("Tag Actions", tableName: "Workspace") }, icon: { Image(systemName: "ellipsis") })
            }
            .shadowBarItem()
            .accessibilityIdentifier(LibraryAccessibilityID.tagActions)
          }
        }
      }
      .shadowScreen(.pushed)
      .tagEditing(editing)
      .task(id: attempt) { await pages.run { [tag] in services.workspace.observe(TaggedPages.kinds) { try TaggedPages.load(tag, in: $0) } } }
  }

  @ViewBuilder
  private var content: some View {
    switch pages.state {
    case .loading: ShadowLoading(Text("Loading", tableName: "Workspace"))
    case .failed(let failure): LibraryFailure(failure: failure, identifier: LibraryAccessibilityID.tagRetry) { attempt += 1 }
    case .loaded(let list):
      if let tag = list.tag { self.list(tag, list.pages) } else { gone }
    }
  }

  private var gone: some View {
    ShadowContentUnavailable(
      Text("This tag is gone", tableName: "Workspace"), systemImage: "tag.slash", message: Text("It was deleted or merged into another tag.", tableName: "Workspace")
    ) {
      Button {
        window.navigator.open(.home)
      } label: {
        Text("Go Home", tableName: "Workspace")
      }
      .accessibilityIdentifier(LibraryAccessibilityID.tagGoHome)
    }
  }

  @ViewBuilder
  private func list(_ tag: TagRecord, _ pages: [RecentPage]) -> some View {
    if pages.isEmpty {
      ShadowContentUnavailable(
        Text("No page has this tag", tableName: "Workspace"), systemImage: "tag",
        message: Text("Add it on a page, or drop a page on the tag in the list of tags.", tableName: "Workspace"))
    } else {
      List {
        // Not the header of a section, which the Mac keeps at the top on a white ground.
        HStack(spacing: Spacing.space2) {
          TagDot(color: tag.color)
          ShadowSectionHeader(Text("\(pages.count) pages", tableName: "Workspace"))
        }
        .listRowSeparator(.hidden)
        ForEach((PageSort(rawValue: sort) ?? .newest).sorted(pages)) { page in
          PageListRow(page: page, identifier: LibraryAccessibilityID.taggedPage(page.id)) { window.navigator.push(.page(page.id)) }
            .contextMenu {
              Group {
                PageActionsMenu(page: page.id, known: page.page)
                Section { removeButton(tag, page.id) }
              }
              .shadowMenuContent()
            }
            .swipeActions { removeButton(tag, page.id) }
        }
      }
      .screenListStyle()
    }
  }

  private func removeButton(_ tag: TagRecord, _ page: PageID) -> some View {
    Button {
      window.perform(LibraryErrors.headline) {
        try await TagWrites(services.workspace).remove(tag.id, from: [page])
        window.say(
          LocalizedStringResource("Tag removed.", table: "Workspace"), systemImage: "tag.slash",
          action: PageActions(services: services, window: window).undo { actions in try await TagWrites(actions.services.workspace).add(tag.id, to: [page]) })
      }
    } label: {
      Label(title: { Text("Remove Tag", tableName: "Workspace") }, icon: { Image(systemName: "tag.slash") })
    }
    .accessibilityIdentifier(LibraryAccessibilityID.taggedPageRemove)
  }

  private var sortMenu: some View {
    Menu {
      Section {
        ForEach(PageSort.allCases, id: \.self) { choice in
          ShadowMenuChoice(isSelected: choice.rawValue == sort, identifier: LibraryAccessibilityID.tagSort(choice.rawValue)) {
            sort = choice.rawValue
          } title: {
            Text(choice.name)
          }
        }
      } header: {
        Text("Sort by", tableName: "Workspace")
      }
      .shadowMenuContent()
    } label: {
      Label(title: { Text("Sort by", tableName: "Workspace") }, icon: { Image(systemName: "arrow.up.arrow.down") })
    }
    .accessibilityIdentifier(LibraryAccessibilityID.tagSortMenu)
  }
}
