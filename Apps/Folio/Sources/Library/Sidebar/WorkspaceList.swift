import FolioCore
import ShadowAppShell
import ShadowDesignSystem
import SwiftUI

/// The way through the workspace: the sidebar of a wide window, and the first screen of a compact one, where the tab bar already has what is above the pages.
struct WorkspaceList: View {
  enum Kind {
    case sidebar, screen
  }

  let kind: Kind
  let services: FolioServices
  let window: FolioWindowModel
  @State private var outline: SidebarOutline
  @State private var editing: TagEditing
  @State private var isManagingTags = false
  @State private var recents = ReadObserver<[RecentPage]>()
  @AppStorage private var showsFavorites: Bool
  @AppStorage private var showsTags: Bool
  @Environment(\.layoutDirection) private var direction

  init(kind: Kind, services: FolioServices, window: FolioWindowModel) {
    self.kind = kind
    self.services = services
    self.window = window
    _outline = State(initialValue: SidebarOutline(services: services, window: window))
    _editing = State(initialValue: TagEditing(services: services, window: window))
    _showsFavorites = AppStorage(wrappedValue: true, "com.shadow.apps.folio.sidebar.favorites", store: services.defaults)
    _showsTags = AppStorage(wrappedValue: true, "com.shadow.apps.folio.sidebar.tags", store: services.defaults)
  }

  private var library: WorkspaceLibrary { services.library }
  private var actions: PageActions { outline.actions }

  var body: some View {
    Group {
      if let tree = library.tree {
        list(tree)
      } else if let failure = library.failure {
        LibraryFailure(failure: failure, identifier: LibraryAccessibilityID.sidebarRetry) { library.retry() }
      } else {
        ShadowLoading(Text("Loading", tableName: "Workspace"))
      }
    }
    .onChange(of: library.revision, initial: true) { outline.refresh() }
    .onChange(of: window.navigator.root) { outline.refresh() }
    .toolbar {
      #if os(iOS)
        if let settings = library.settings, WorkspaceMark.isShown(for: settings) {
          ToolbarItem(placement: .topBarLeading) { WorkspaceMark(settings: settings).shadowBarItem() }
        }
      #endif
      ToolbarItem(placement: .primaryAction) { NewMenu(container: .workspace, identifier: LibraryAccessibilityID.sidebarNew, actions: actions).shadowBarItem() }
    }
    .task { if kind == .screen { await recents.run { RecentPages(services.workspace).observeOpened(limit: Self.recentCount) } } }
    .tagEditing(editing)
    .sheet(isPresented: $isManagingTags) { ManageTagsSheet().environment(services).environment(window).shadowTheme() }
  }

  private func list(_ tree: SidebarTree) -> some View {
    ScrollViewReader { proxy in
      List(selection: Binding(get: { outline.selection }, set: { if let item = $0 { outline.choose(item) } })) {
        if let failure = library.failure {
          LibraryFailureRow(failure: failure, identifier: LibraryAccessibilityID.sidebarRetry) { library.retry() }
        }
        #if os(macOS)
          if let settings = library.settings, WorkspaceMark.isShown(for: settings) { Section { WorkspaceMark(settings: settings) } }
        #endif
        if kind == .sidebar { places }
        if !tree.favorites.isEmpty { favorites(tree.favorites) }
        if kind == .screen, let recent = recents.state.value, !recent.isEmpty { self.recent(recent) }
        pages(tree)
        if let tags = library.tags, !tags.items.isEmpty { self.tags(tags) }
        end
      }
      .shadowListStyle(kind == .sidebar ? .sidebar : .grouped)
      .onDrop(of: DroppedFiles.types, isTargeted: nil, perform: takeFiles)
      .onKeyPress(keys: [.leftArrow, .rightArrow], phases: [.down, .repeat], action: turn)
      #if os(macOS)
        .onDeleteCommand { if let line = outline.selectedLine { actions.trash([line.id]) } }
      #endif
      .onChange(of: outline.sought, initial: true) { _, page in
        guard let page else { return }
        proxy.scrollTo(page)
        outline.foundSought()
      }
    }
  }

  private var places: some View {
    Section {
      place(.home, Text("Home", tableName: "Workspace"), "house")
      place(.search, Text("Search", tableName: "Workspace"), "magnifyingglass")
      place(.templates, Text("Templates", tableName: "Workspace"), "square.on.square.dashed")
      if library.waitingCount > 0 { conflicts }
    }
  }

  private var conflicts: some View { place(.conflicts, Text("Conflicts", tableName: "Workspace"), "exclamationmark.triangle", badge: .alert(library.waitingCount)) }

  private var end: some View {
    Section {
      if kind == .screen, library.waitingCount > 0 { conflicts }
      place(.trash, Text("Trash", tableName: "Workspace"), "trash")
        .takesPages { actions.trash($0) }
      #if os(iOS)
        // The Mac has the app menu and Command-comma for this; an iPad's sidebar is the only way there.
        if kind == .sidebar { place(.settings, Text("Settings", tableName: "Workspace"), "gearshape") }
      #endif
    }
  }

  private func place(_ place: FolioPlace, _ title: Text, _ systemImage: String, badge: ShadowSidebarBadge? = nil) -> some View {
    ShadowSidebarLabel(title, systemImage: systemImage, badge: badge)
      .contentShape(Rectangle())
      .simultaneousGesture(TapGesture().onEnded { outline.choose(.place(place)) })
      .tag(SidebarItem.place(place))
      .typeSelectEquivalent(title)
      .accessibilityElement(children: .combine)
      .accessibilityAddTraits(.isButton)
      .accessibilityAction { outline.choose(.place(place)) }
      .accessibilityIdentifier(LibraryAccessibilityID.sidebarPlace(place.text))
  }

  private func recent(_ pages: [RecentPage]) -> some View {
    Section {
      ScrollView(.horizontal) {
        HStack(alignment: .top, spacing: Spacing.space3) {
          ForEach(pages) { page in RecentCard(page: page, identifier: LibraryAccessibilityID.recent(page.id)) { window.navigator.open(.page(page.id)) } }
        }
      }
      .scrollIndicators(.hidden)
      .scrollClipDisabled()
      .listRowInsets(EdgeInsets())
      .listRowBackground(Color.clear)
    } header: {
      header(Text("Recent", tableName: "Workspace"))
    }
  }

  private func favorites(_ pages: [PageSummary]) -> some View {
    section(Text("Favorites", tableName: "Workspace"), isExpanded: $showsFavorites, identifier: LibraryAccessibilityID.sidebarFavorites) {
      ForEach(pages.map(FavoriteLine.init)) { line in
        OutlinePageLabel(page: line.page)
          .accessibilityAddTraits(.isButton)
          .accessibilityIdentifier(LibraryAccessibilityID.favorite(line.page.id))
          .choosing(line.id, in: outline)
          .contextMenu {
            Group {
              PageActionsMenu(page: line.page.id, known: line.page)
              FavoriteStepItems(page: line.page.id, actions: actions)
            }
            .shadowMenuContent()
          }
          #if os(iOS)
            .modifier(
              ListRowInsertion(type: PageDrag.type, accepts: { !$0.isEmpty }) { names, edge in
                let ids = pages.map(\.id)
                add(PageDrag.pages(named: names), to: ids, at: (ids.firstIndex(of: line.page.id) ?? ids.count) + (edge == .bottom ? 1 : 0))
              })
          #endif
          .tag(line.id)
          .typeSelectEquivalent(PageWords.text(line.page))
      }
      .onMove { from, to in move(pages.map(\.id), from: from, to: to) }
      .onInsert(of: [PageDrag.type]) { index, providers in add(PageDrag.pages(in: providers), to: pages.map(\.id), at: index) }
    }
  }

  private func pages(_ tree: SidebarTree) -> some View {
    Section {
      if tree.isEmpty {
        VStack(alignment: .leading, spacing: Spacing.space2) {
          Text("There are no pages yet.", tableName: "Workspace").shadowFont(.footnote).shadowSidebarRowForeground(.textSecondary)
          Button {
            actions.new(.page, in: .workspace)
          } label: {
            Text("New Page", tableName: "Workspace")
          }
          .buttonStyle(.shadowTinted)
          .accessibilityIdentifier(LibraryAccessibilityID.sidebarFirstPage)
        }
        .padding(.vertical, Spacing.space1)
      }
      ForEach(outline.lines) { line in
        OutlineRow(line: line, outline: outline)
          .tag(SidebarItem.place(.page(line.id)))
          .typeSelectEquivalent(PageWords.text(line.page))
          .listRowSeparator(.hidden)
          .swipeActions(edge: .trailing) { if kind == .screen { trashButton(line.id) } }
      }
      #if os(iOS)
        // A list lets its rows be dragged only where it also takes something between them.
        .onInsert(of: [PageDrag.type]) { index, providers in outline.insert(PageDrag.pages(in: providers), at: index) }
      #endif
    } header: {
      header(Text("Pages", tableName: "Workspace"))
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
        .takesPages { actions.move($0, to: .workspace, at: .first) }
    }
  }

  private func trashButton(_ page: PageID) -> some View {
    Button(role: .destructive) {
      actions.trash([page])
    } label: {
      Label(title: { Text("Move to Trash", tableName: "Workspace") }, icon: { Image(systemName: "trash") })
    }
    .accessibilityIdentifier(LibraryAccessibilityID.sidebarSwipeTrash)
  }

  private func tags(_ list: TagList) -> some View {
    section(Text("Tags", tableName: "Workspace"), isExpanded: $showsTags, identifier: LibraryAccessibilityID.sidebarTags) {
      ForEach(list.items) { item in
        TagRowLabel(tag: item.tag, pageCount: item.pageCount)
          .accessibilityAddTraits(.isButton)
          .accessibilityAction { outline.choose(.place(.tag(item.tag.id))) }
          .accessibilityIdentifier(LibraryAccessibilityID.tag(item.tag.id))
          .simultaneousGesture(TapGesture().onEnded { outline.choose(.place(.tag(item.tag.id))) })
          .takesPages { actions.add(item.tag, to: $0) }
          .contextMenu { TagActionsMenu(tag: item.tag, editing: editing).shadowMenuContent() }
          .tag(SidebarItem.place(.tag(item.tag.id)))
          .typeSelectEquivalent(Text(verbatim: item.tag.name))
      }
      Button {
        isManagingTags = true
      } label: {
        Text("Manage Tags…", tableName: "Workspace").shadowFont(.footnote).shadowSidebarRowForeground(.textSecondary)
      }
      .buttonStyle(.plain)
      .selectionDisabled()
      .accessibilityIdentifier(LibraryAccessibilityID.sidebarManageTags)
    }
  }

  /// Only a sidebar draws its own arrow beside a section it can close.
  @ViewBuilder
  private func section<Content: View>(_ title: Text, isExpanded: Binding<Bool>, identifier: String, @ViewBuilder content: () -> Content) -> some View {
    if kind == .sidebar {
      Section(isExpanded: isExpanded, content: content) { header(title) }
    } else {
      Section {
        if isExpanded.wrappedValue { content() }
      } header: {
        Button {
          withAnimation(.shadow(.fast)) { isExpanded.wrappedValue.toggle() }
        } label: {
          HStack {
            header(title)
            Spacer()
            Image(systemName: "chevron.forward").shadowFont(.caption).foregroundStyle(ShadowColor.textTertiary)
              .rotationEffect(.degrees(isExpanded.wrappedValue ? (direction == .rightToLeft ? -90 : 90) : 0))
              .accessibilityHidden(true)
          }
          .frame(minHeight: ShadowMetrics.tapTarget)
          .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityValue(isExpanded.wrappedValue ? Text("Shown", tableName: "Workspace") : Text("Hidden", tableName: "Workspace"))
        .accessibilityIdentifier(identifier)
      }
    }
  }

  @ViewBuilder
  private func header(_ title: Text) -> some View { if kind == .sidebar { ShadowSidebarHeader(title) } else { ShadowSectionHeader(title) } }

  private func turn(_ press: KeyPress) -> KeyPress.Result {
    guard press.modifiers.isDisjoint(with: [.command, .option, .control, .shift]) else { return .ignored }
    let isForward = (press.key == .rightArrow) == (direction == .leftToRight)
    return (isForward ? outline.expandSelection() : outline.collapseSelection()) ? .handled : .ignored
  }

  private func move(_ pages: [PageID], from: IndexSet, to: Int) {
    guard let first = from.first, pages.indices.contains(first) else { return }
    actions.moveFavorite(pages[first], to: Self.position(at: to, among: pages, of: [pages[first]]))
  }

  private func add(_ dragged: [PageID], to pages: [PageID], at index: Int) {
    let position = Self.position(at: index, among: pages, of: dragged)
    for page in dragged { actions.moveFavorite(page, to: position) }
  }

  /// Before the first page from there on that stays where it is: one that is dragged itself is no place to go before.
  static func position(at index: Int, among pages: [PageID], of dragged: [PageID]) -> PagePosition {
    pages.dropFirst(index).first { !dragged.contains($0) }.map { .before($0) } ?? .last
  }

  private func takeFiles(_ providers: [NSItemProvider]) -> Bool {
    guard let dropped = DroppedFiles(providers) else { return false }
    Task { window.importFiles(await dropped.urls()) }
    return true
  }

  private static let recentCount = 12
}

extension View {
  /// A row or a header that does something with the pages dropped on it.
  fileprivate func takesPages(perform: @escaping ([PageID]) -> Void) -> some View { modifier(PageTarget(perform: perform)) }
}

private struct PageTarget: ViewModifier {
  let perform: ([PageID]) -> Void
  @State private var isTargeted = false

  func body(content: Content) -> some View {
    content
      .overlay { if isTargeted { OutlineDropFrame() } }
      #if os(macOS)
        .onDrop(of: [PageDrag.type], isTargeted: $isTargeted) { providers in
          perform(PageDrag.pages(in: providers))
          return true
        }
      #else
        .background {
          ListRowDrop(
            type: PageDrag.type,
            hover: { drag in
              isTargeted = !drag.names.isEmpty
              return isTargeted
            }, leave: { isTargeted = false }, take: { perform(PageDrag.pages(named: $0.names)) })
        }
      #endif
  }
}

private struct FavoriteLine: Identifiable {
  let page: PageSummary

  var id: SidebarItem { .favorite(page.id) }
}

private struct FavoriteStepItems: View {
  let page: PageID
  let actions: PageActions

  var body: some View {
    let pages = actions.services.library.tree?.favorites.map(\.id) ?? []
    let index = pages.firstIndex(of: page)
    Section {
      Button {
        if let index, index > 0 { actions.moveFavorite(page, to: .before(pages[index - 1])) }
      } label: {
        Label(title: { Text("Move Up", tableName: "Workspace") }, icon: { Image(systemName: "arrow.up") })
      }
      .disabled(index == nil || index == 0)
      .accessibilityIdentifier(LibraryAccessibilityID.favoriteUp)
      Button {
        if let index, index + 1 < pages.count { actions.moveFavorite(page, to: .after(pages[index + 1])) }
      } label: {
        Label(title: { Text("Move Down", tableName: "Workspace") }, icon: { Image(systemName: "arrow.down") })
      }
      .disabled(index == nil || index == pages.count - 1)
      .accessibilityIdentifier(LibraryAccessibilityID.favoriteDown)
    }
  }
}
