import FolioCore
import ShadowDesignSystem
import SwiftUI

/// Something new, made with the fewest keys: the title has the focus, and Return makes it and opens it.
struct NewPageSheet: View {
  let container: PageContainer

  var body: some View { NewPageForm(container: container) }
}

/// Where something new goes. A folder goes only into folders, so for one the nearest folder around the chosen place takes over.
nonisolated enum NewPagePlace {
  static func place(for variant: PageVariant, chosen: PageContainer, in tree: SidebarTree?) -> PageContainer {
    guard variant == .folder, let parent = chosen.parent else { return chosen }
    let around = (tree?.ancestors(of: parent) ?? []) + [parent]
    return around.last { tree?[$0]?.variant.known == .folder }.map(PageContainer.page) ?? .workspace
  }
}

private struct NewPageForm: View {
  @State private var variant = PageVariant.page
  @State private var title = ""
  @State private var chosen: PageContainer
  @State private var isChoosingPlace = false
  @State private var isPlaceSettled = true
  @State private var work = SheetWork()
  @FocusState private var isTitleFocused: Bool
  @Environment(FolioServices.self) private var services
  @Environment(FolioWindowModel.self) private var window
  @Environment(\.dismiss) private var dismiss

  init(container: PageContainer) {
    _chosen = State(initialValue: container)
  }

  var body: some View {
    VStack(alignment: .leading, spacing: Spacing.space4) {
      if !chosen.isDatabase {
        Picker(selection: $variant) {
          ForEach([PageVariant.page, .database, .folder], id: \.self) { Text(PageWords.kind($0)).tag($0) }
        } label: {
          Text("Kind", tableName: "Workspace")
        }
        .pickerStyle(.segmented)
        .labelsHidden()
        .accessibilityIdentifier(LibraryAccessibilityID.newKind)
      }
      TextField(text: $title) { Text("Title", tableName: "Workspace") }
        .focused($isTitleFocused)
        .submitLabel(.done)
        .onSubmit(create)
        .shadowField(isFocused: isTitleFocused, identifier: LibraryAccessibilityID.newTitle)
        .onAppear { isTitleFocused = true }
      place
      if !chosen.isDatabase {
        Button {
          window.navigator.sheet = .templatePicker(.newPage(chosen))
        } label: {
          Label(title: { Text("From Template…", tableName: "Workspace") }, icon: { Image(systemName: "square.on.square.dashed") })
        }
        .buttonStyle(.shadowPlain)
        .accessibilityIdentifier(LibraryAccessibilityID.newFromTemplate)
      }
    }
    .shadowAnimation(.fast, value: isChoosingPlace)
    .fieldsSheet()
    .shadowSheetHeader(
      heading, cancel: ShadowSheetCancel(Text("Cancel", tableName: "Workspace"), identifier: LibraryAccessibilityID.newCancel) { dismiss() },
      confirm: ShadowSheetConfirm(Text("Create", tableName: "Workspace"), isDisabled: work.isBusy || !isPlaceSettled, identifier: LibraryAccessibilityID.newCreate, action: create)
    )
    .shadowSheetStyle(LibraryMetrics.fieldsSheetStyle)
    #if !os(macOS)
      .sheet(isPresented: $isChoosingPlace, onDismiss: { isTitleFocused = true }) {
        placePicker
        .shadowSheetHeader(
          Text("Location", tableName: "Workspace"), contentInsets: .none,
          cancel: ShadowSheetCancel(Text("Done", tableName: "Workspace"), systemImage: "checkmark", identifier: LibraryAccessibilityID.newPlaceDone) {
            isChoosingPlace = false
          }
        )
        .shadowSheetStyle(.form)
        .environment(services)
        .shadowTheme()
      }
    #endif
    .failureAlert(work)
  }

  private var destination: PageContainer { NewPagePlace.place(for: variant, chosen: chosen, in: services.library.tree) }

  private var heading: Text {
    if chosen.isDatabase { return Text("New Row", tableName: "Workspace") }
    return switch variant {
    case .page: Text("New Page", tableName: "Workspace")
    case .database: Text("New Database", tableName: "Workspace")
    case .folder: Text("New Folder", tableName: "Workspace")
    }
  }

  @ViewBuilder
  private var place: some View {
    Button {
      isChoosingPlace.toggle()
    } label: {
      HStack(spacing: Spacing.space2) {
        Text("Location", tableName: "Workspace").foregroundStyle(ShadowColor.textSecondary)
        Text(verbatim: name(of: destination)).foregroundStyle(ShadowColor.textPrimary).lineLimit(2).truncationMode(.middle).multilineTextAlignment(.leading)
        Image(systemName: Self.expands && isChoosingPlace ? "chevron.up" : "chevron.down")
          .shadowFont(.caption)
          .foregroundStyle(ShadowColor.textTertiary)
          .accessibilityHidden(true)
      }
      .shadowFont(.body)
      .frame(minHeight: ShadowDensity.current == .touch ? ShadowMetrics.tapTarget : ShadowMetrics.rowMac)
      .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .accessibilityElement(children: .combine)
    .accessibilityAddTraits(.isButton)
    .accessibilityIdentifier(LibraryAccessibilityID.newPlace)
    if Self.expands, isChoosingPlace { placePicker }
  }

  private var placePicker: some View {
    PagePicker(
      selection: Binding(get: { destination }, set: { chosen = $0 }), places: variant == .folder ? .folders : variant == .database ? .pages : .pagesAndDatabases,
      isSettled: $isPlaceSettled
    ) {
      isChoosingPlace = false
      isTitleFocused = true
    }
    .onDisappear { isPlaceSettled = true }
  }

  /// A sheet over the keyboard has no room for the tree, so there it opens in one of its own.
  private static var expands: Bool { ShadowDensity.current != .touch }

  private func name(of container: PageContainer) -> String {
    guard let parent = container.parent else { return PageWords.workspace }
    guard let tree = services.library.tree, let page = services.library.summary(of: parent) else { return PageWords.untitled }
    return PageWords.path(tree.ancestors(of: parent).compactMap { tree[$0] } + [page])
  }

  private func create() {
    let actions = PageActions(services: services, window: window)
    work.finish {
      let place = destination
      let made = try await actions.make(place.isDatabase ? .page : variant, titled: title, in: place)
      dismiss()
      actions.show(made, from: place.parent)
    }
  }
}
