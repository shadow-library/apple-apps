import ReaderCore
import ShadowAppShell
import ShadowDesignSystem
import SwiftUI

struct LibraryView: View {
  let hooks: LibraryHooks
  let navigate: (LibraryRoute) -> Void
  @State private var model: LibraryModel

  init(context: LibraryContext, hooks: LibraryHooks, navigate: @escaping (LibraryRoute) -> Void) {
    self.hooks = hooks
    self.navigate = navigate
    _model = State(initialValue: LibraryModel(context: context))
  }

  var body: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: Spacing.space5) {
        Picker(selection: $model.filter) {
          ForEach(LibraryFilter.allCases) { filter in LibraryText.filter(filter).tag(filter) }
        } label: {
          Text("Show", tableName: "Library")
        }
        .pickerStyle(.segmented)
        .labelsHidden()
        .accessibilityIdentifier(LibraryAccessibilityID.filter)
        if let shelves = model.shelves.state.value, !shelves.shelves.isEmpty {
          ShelfChips(shelves: shelves, selection: Binding(get: { model.activeShelf }, set: { model.shelf = $0 }))
        }
        content
      }
      .padding(.horizontal, Spacing.space4)
      .padding(.bottom, Spacing.space6)
      .frame(maxWidth: ShadowMetrics.readableWidth * 1.5)
      .frame(maxWidth: .infinity)
    }
    .navigationTitle(Text("Library", tableName: "Library"))
    .searchRootScreen()
    .librarySearchable(text: $model.search)
    .toolbar { toolbar }
    .task { await model.observeLibrary() }
    .task(id: model.listLoad) { await model.observeList() }
    .task(id: model.search) { await model.runSearch() }
    .removesFromLibrary($model.removing) { await model.remove($0) }
    .sheet(item: $model.options) { options in
      LibraryItemSheet(options: options, context: model.context) { navigate(.novel(options.id)) }
    }
    .sheet(isPresented: $model.managingShelves) {
      ManageShelvesSheet(library: model.context.library)
    }
    .libraryFailureAlert($model.failure)
  }

  @ViewBuilder
  private var content: some View {
    switch model.list.state {
    case .loading:
      ProgressView()
        .frame(maxWidth: .infinity, minHeight: 160)
        .accessibilityIdentifier(LibraryAccessibilityID.loading)
    case .failed(let error):
      ShadowContentUnavailable(Text("Your library couldn’t be read", tableName: "Library"), kind: .error, message: error.text, identifier: LibraryAccessibilityID.failed) {
        Button {
          model.retry()
        } label: {
          Text("Try Again", tableName: "Library")
        }
        .accessibilityIdentifier(LibraryAccessibilityID.retry)
      }
    case .loaded:
      if model.isLibraryEmpty {
        emptyLibrary
      } else if let items = model.shownItems, !items.isEmpty {
        LibraryItems(
          items: items, layout: model.layout, shelves: model.shelves.state.value?.shelves ?? [], model: model, open: open, showDetails: { navigate(.novel($0)) })
      } else if model.isSearching {
        ShadowContentUnavailable(
          Text("No matches", tableName: "Library"), kind: .noResults,
          message: Text("No title or author in this view matches “\(model.search)”.", tableName: "Library"), identifier: LibraryAccessibilityID.noMatches
        ) {
          Button {
            model.search = ""
          } label: {
            Text("Clear Search", tableName: "Library")
          }
          .accessibilityIdentifier(LibraryAccessibilityID.clearSearch)
        }
      } else {
        ShadowContentUnavailable(
          Text("Nothing here yet", tableName: "Library"), systemImage: "books.vertical", message: emptyFilterMessage, identifier: LibraryAccessibilityID.emptyFilter)
      }
    }
  }

  private func open(_ item: LibraryEntry) {
    guard item.isOnDevice else { return navigate(.novel(item.work.novel)) }
    hooks.openReader(item.work.novel, item.progress?.currentAnchor)
  }

  private var emptyFilterMessage: Text {
    if model.activeShelf != nil { return Text("No novel on this shelf matches this view.", tableName: "Library") }
    switch model.filter {
    case .reading: return Text("Novels you start reading show up here.", tableName: "Library")
    case .planned: return Text("Mark a novel as Planned to keep it here for later.", tableName: "Library")
    case .finished: return Text("Novels you finish show up here.", tableName: "Library")
    case .all: return Text("No novel matches this view.", tableName: "Library")
    }
  }

  private var emptyLibrary: some View {
    ShadowContentUnavailable(
      Text("Your library is empty", tableName: "Library"), systemImage: "books.vertical",
      message: Text("Import a reading copy from Novel Forge, or find a novel in a catalog.", tableName: "Library"), identifier: LibraryAccessibilityID.emptyLibrary
    ) {
      Button {
        model.context.importer.choose()
      } label: {
        Text("Import a Novel", tableName: "Library")
      }
      .accessibilityIdentifier(LibraryAccessibilityID.emptyImport)
      if let browse = hooks.browseCatalog {
        Button(action: browse) { Text("Browse a Catalog", tableName: "Library") }
          .buttonStyle(.shadowTinted)
          .accessibilityIdentifier(LibraryAccessibilityID.emptyBrowse)
      }
    }
  }

  @ToolbarContentBuilder
  private var toolbar: some ToolbarContent {
    if let updates = hooks.updates {
      ToolbarItem(placement: .primaryAction) {
        Button(action: updates.show) {
          Label {
            Text("Updates", tableName: "Library")
          } icon: {
            Image(systemName: "bell")
          }
        }
        .shadowBadge(count: updates.count)
        .shadowBarItem()
        .accessibilityIdentifier(LibraryAccessibilityID.updates)
      }
    }
    ToolbarItem(placement: .primaryAction) {
      Button {
        model.context.importer.choose()
      } label: {
        Label {
          Text("Import a Novel", tableName: "Library")
        } icon: {
          Image(systemName: "square.and.arrow.down")
        }
      }
      .shadowBarItem()
      .accessibilityIdentifier(LibraryAccessibilityID.importNovel)
    }
    ToolbarItem(placement: .primaryAction) {
      Menu {
        Group {
          ForEach(LibrarySort.allCases, id: \.self) { sort in
            ShadowMenuChoice(isSelected: model.sort == sort, identifier: LibraryAccessibilityID.sortOption(sort)) {
              model.sort = sort
            } title: {
              LibraryText.sort(sort)
            }
          }
          Divider()
          ForEach(LibraryLayout.allCases) { layout in
            ShadowMenuChoice(isSelected: model.layout == layout, identifier: LibraryAccessibilityID.layoutOption(layout)) {
              model.layout = layout
            } title: {
              LibraryText.layout(layout)
            }
          }
          Divider()
          Button {
            model.managingShelves = true
          } label: {
            Label {
              Text("Manage Shelves", tableName: "Library")
            } icon: {
              Image(systemName: "books.vertical")
            }
          }
          .accessibilityIdentifier(LibraryAccessibilityID.manageShelves)
          Button {
            navigate(.storage)
          } label: {
            Label {
              Text("Storage", tableName: "Library")
            } icon: {
              Image(systemName: "internaldrive")
            }
          }
          .accessibilityIdentifier(LibraryAccessibilityID.storage)
        }
        .shadowMenuContent()
      } label: {
        Label {
          Text("View Options", tableName: "Library")
        } icon: {
          Image(systemName: "line.3.horizontal.decrease")
        }
      }
      .shadowBarItem()
      .accessibilityIdentifier(LibraryAccessibilityID.viewMenu)
    }
  }
}

extension View {
  fileprivate func librarySearchable(text: Binding<String>) -> some View {
    #if os(iOS)
      searchable(text: text, placement: .navigationBarDrawer(displayMode: .always), prompt: Text("Title or author", tableName: "Library"))
    #else
      searchable(text: text, prompt: Text("Title or author", tableName: "Library"))
    #endif
  }

  func removesFromLibrary(_ removing: Binding<LibraryEntry?>, remove: @escaping (LibraryEntry) async -> Void) -> some View {
    shadowAlert(
      Text("Remove this novel from your library?", tableName: "Library"),
      isPresented: Binding(get: { removing.wrappedValue != nil }, set: { if !$0 { removing.wrappedValue = nil } }), presenting: removing.wrappedValue
    ) { item in
      Button(role: .destructive) {
        Task { await remove(item) }
      } label: {
        Text("Remove from Library", tableName: "Library")
      }
      .accessibilityIdentifier(LibraryAccessibilityID.removeConfirm)
      Button(role: .cancel) {
      } label: {
        Text("Cancel", tableName: "Library")
      }
      .accessibilityIdentifier(LibraryAccessibilityID.removeCancel)
    } message: { item in
      Text(
        "“\(item.work.title)” and its bookmarks leave your library on every device. Its downloaded text is removed from this device; on your other devices it stays until you remove it in Storage. Your reading place is kept.",
        tableName: "Library")
    }
  }

  func removesDownload(_ removing: Binding<LibraryEntry?>, remove: @escaping () async -> Void) -> some View {
    shadowAlert(
      Text("Remove this download?", tableName: "Library"),
      isPresented: Binding(get: { removing.wrappedValue != nil }, set: { if !$0 { removing.wrappedValue = nil } }), presenting: removing.wrappedValue
    ) { _ in
      Button(role: .destructive) {
        Task { await remove() }
      } label: {
        Text("Remove Download", tableName: "Library")
      }
      .accessibilityIdentifier(LibraryAccessibilityID.removeDownloadConfirm)
      Button(role: .cancel) {
      } label: {
        Text("Cancel", tableName: "Library")
      }
      .accessibilityIdentifier(LibraryAccessibilityID.removeDownloadCancel)
    } message: { item in
      Text(
        "This removes the downloaded text and images of “\(item.work.title)”. Your reading place and bookmarks are kept. You can download it again from its catalog, or import its file again.",
        tableName: "Library")
    }
  }

  func libraryFailureAlert(_ failure: Binding<PresentedError?>) -> some View {
    shadowAlert(
      Text(verbatim: failure.wrappedValue?.headline ?? ""), isPresented: Binding(get: { failure.wrappedValue != nil }, set: { if !$0 { failure.wrappedValue = nil } }),
      presenting: failure.wrappedValue
    ) { _ in
      Button {
        failure.wrappedValue = nil
      } label: {
        Text("OK", tableName: "Library")
      }
      .accessibilityIdentifier(LibraryAccessibilityID.alertOK)
    } message: { presented in
      if let detail = presented.detail { Text(verbatim: detail) }
    }
  }
}

private struct ShelfChips: View {
  let shelves: ShelfList
  @Binding var selection: UUID?

  var body: some View {
    ScrollView(.horizontal) {
      HStack(spacing: Spacing.space2) {
        ShadowTag(
          Text("All Shelves", tableName: "Library"), identifier: LibraryAccessibilityID.shelvesAll,
          isSelected: Binding(get: { selection == nil }, set: { if $0 { selection = nil } }))
        ForEach(shelves.shelves, id: \.shelf.id) { summary in
          ShadowTag(
            Text(verbatim: summary.shelf.name), identifier: LibraryAccessibilityID.shelfChip(summary.shelf.id),
            isSelected: Binding(get: { selection == summary.shelf.id }, set: { selection = $0 ? summary.shelf.id : nil }))
        }
      }
    }
    .scrollIndicators(.hidden)
    .scrollsToPageEdges()
  }
}
