import NovelForgeCore
import ShadowAppShell
import ShadowCore
import ShadowDesignSystem
import ShadowJobs
import ShadowStore
import SwiftUI

struct NovelForgeShell: View {
  @State private var library: LibraryModel
  @State private var navigators = NovelNavigators()
  @State private var readers = NovelReaders()
  @State private var columnVisibility = Self.launchVisibility
  @State private var fitsAllColumns = false
  @State private var libraryColumns = LibraryColumns()
  @Environment(LibraryWelcomeModel.self) private var welcome
  @Environment(\.horizontalSizeClass) private var sizeClass

  /// `trustedClock` is the vault's, from which the card actions' lease clock is built as the job runtime builds its own.
  init(store: VaultStore, ageGate: AgeGate, trustedClock: TrustedClock) {
    _library = State(initialValue: LibraryModel(store: store, ageGate: ageGate, leases: LeaseClock(trusted: trustedClock)))
  }

  var body: some View {
    @Bindable var library = library
    root
      .environment(library)
      .environment(navigators.current(for: library.selection))
      .focusedSceneValue(\.newNovel, library.presenting == nil ? { startNovel() } : nil)
      .focusedSceneValue(\.novelNavigator, library.selection.map { navigators.navigator(for: $0) })
      .onChange(of: NovelLayout(sizeClass: sizeClass), initial: true) { _, layout in navigators.layout = layout }
      .background {
        Color.clear
          .onGeometryChange(for: Bool.self) {
            LibraryColumns.fit($0.size)
          } action: {
            fitsAllColumns = $0
          }
          .ignoresSafeArea()
      }
      .onChange(of: library.selection) { old, selection in
        if old == nil, selection != nil { arrangeColumns { $0.select(from: $1, fits: $2) } }
      }
      .onChange(of: fitsAllColumns) {
        if library.selection != nil { arrangeColumns { $0.resize(from: $1, fits: $2) } }
      }
      .task(id: library.generation) { await library.observe() }
      .onChange(of: library.state) {
        library.reconcileSelection()
        if library.state.value != nil {
          let keeping = library.knownNovels.union(library.selection.map { [$0] } ?? [])
          navigators.prune(keeping: keeping)
          readers.prune(keeping: keeping)
        }
      }
      .modifier(DeleteNovelAlert(library: library))
      .sheet(item: $library.presenting) { sheet in sheetContent(sheet) }
      .shadowAlert(
        Text("Something went wrong", tableName: "Navigation"), isPresented: Binding(get: { library.failure != nil }, set: { if !$0 { library.failure = nil } }),
        presenting: library.failure
      ) { _ in
        Button {
          library.failure = nil
        } label: {
          Text("OK", tableName: "Navigation")
        }
      } message: { failure in
        failure.error.text
      }
  }

  private func arrangeColumns(_ arrange: (inout LibraryColumns, NavigationSplitViewVisibility, Bool) -> NavigationSplitViewVisibility) {
    #if os(iOS)
      columnVisibility = arrange(&libraryColumns, columnVisibility, fitsAllColumns)
    #endif
  }

  private static var launchVisibility: NavigationSplitViewVisibility {
    #if os(iOS)
      .doubleColumn
    #else
      .automatic
    #endif
  }

  @ViewBuilder
  private var root: some View {
    if welcome.isDone {
      layout
    } else {
      LibraryWelcome(welcome: welcome, library: library)
    }
  }

  private func startNovel() {
    welcome.dismiss()
    library.present(.create)
  }

  @ViewBuilder
  private var layout: some View {
    switch NovelLayout(sizeClass: sizeClass) {
    case .regular:
      NavigationSplitView(columnVisibility: $columnVisibility) {
        LibrarySidebar(library: library, layout: .regular)
      } content: {
        sections
      } detail: {
        detail
      }
    case .compact:
      CompactShell(library: library, navigators: navigators, readers: readers)
    }
  }

  @ViewBuilder
  private var sections: some View {
    if let novel = library.selection {
      NovelSectionList(navigator: navigators.navigator(for: novel))
    } else {
      unselectedContent
    }
  }

  @ViewBuilder
  private var unselectedContent: some View {
    if columnVisibility == .doubleColumn {
      LibrarySidebar(library: library, layout: .regular)
    } else {
      ShadowContentUnavailable(Text("Choose a novel", tableName: "Navigation"), systemImage: "book.closed").fillingSurface()
        .shadowColumnWidth(.sidebar)
    }
  }

  @ViewBuilder
  private var detail: some View {
    if let novel = library.selection, let section = navigators.navigator(for: novel).section {
      NovelDetailView(navigator: navigators.navigator(for: novel), readers: readers, section: section, context: library.context(for: novel))
        .id(novel)
    } else {
      ShadowContentUnavailable(
        Text("Nothing selected", tableName: "Navigation"), systemImage: "sidebar.left", message: Text("Choose a novel and a section to see it here.", tableName: "Navigation")
      )
      .fillingSurface()
    }
  }

  @ViewBuilder
  private func sheetContent(_ sheet: NovelSheet) -> some View {
    switch sheet {
    case .create: NovelFormSheet(mode: .create, library: library)
    case .edit(let novel): NovelFormSheet(mode: .edit(novel: novel.id, title: novel.displayTitle), library: library)
    case .clone(let novel): NovelFormSheet(mode: .clone(source: novel.id, title: novel.displayTitle), library: library)
    }
  }
}
