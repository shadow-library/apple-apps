import FolioCore
import Foundation
import ShadowAppShell
import ShadowDesignSystem
import SwiftUI

struct TrashScreen: View {
  @Environment(FolioServices.self) private var services
  @Environment(FolioWindowModel.self) private var window
  @State private var trash = ReadObserver<TrashList>()
  @State private var attempt = 0
  @State private var query = ""
  @State private var deleting: TrashList.Item?
  @State private var isEmptying = false

  private var actions: PageActions { PageActions(services: services, window: window) }

  var body: some View {
    content
      .frame(maxWidth: .infinity, maxHeight: .infinity)
      .navigationTitle(Text("Trash", tableName: "Workspace"))
      .toolbar {
        ToolbarItem {
          Button(role: .destructive) {
            isEmptying = true
          } label: {
            Label(title: { Text("Empty Trash", tableName: "Workspace") }, icon: { Image(systemName: "trash.slash") })
          }
          .disabled(trash.state.value?.isEmpty ?? true)
          .shadowBarItem()
          .accessibilityIdentifier(LibraryAccessibilityID.trashEmpty)
        }
      }
      .shadowScreen(.pushed)
      .task(id: attempt) { await trash.run { services.workspace.observe(TrashList.kinds) { try TrashList.load(in: $0) } } }
      .shadowAlert(
        Text("Delete this page forever?", tableName: "Workspace"), isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }), presenting: deleting
      ) { item in
        Button(role: .destructive) {
          window.perform(LibraryErrors.headline) { try await PageWrites(services.workspace).deleteForever([item.id]) }
        } label: {
          Text("Delete Forever", tableName: "Workspace")
        }
        .shadowDestructiveDialogAction()
        .accessibilityIdentifier(LibraryAccessibilityID.trashDeleteConfirm)
        Button(role: .cancel) {
        } label: {
          Text("Cancel", tableName: "Workspace")
        }
        .shadowDialogCancelAction()
        .accessibilityIdentifier(LibraryAccessibilityID.trashDeleteCancel)
      } message: { item in
        if item.insideCount > 0 {
          Text("“\(PageWords.title(item.page))” and the \(item.insideCount) pages inside it are deleted on all your devices. This can’t be undone.", tableName: "Workspace")
        } else {
          Text("“\(PageWords.title(item.page))” is deleted on all your devices. This can’t be undone.", tableName: "Workspace")
        }
      }
      .shadowConfirmationDialog(Text("Empty the trash?", tableName: "Workspace"), isPresented: $isEmptying, titleVisibility: .visible) {
        Button(role: .destructive) {
          empty()
        } label: {
          Text("Empty Trash", tableName: "Workspace")
        }
        .shadowDestructiveDialogAction()
        .accessibilityIdentifier(LibraryAccessibilityID.trashEmptyConfirm)
        Button(role: .cancel) {
        } label: {
          Text("Cancel", tableName: "Workspace")
        }
        .shadowDialogCancelAction()
        .accessibilityIdentifier(LibraryAccessibilityID.trashEmptyCancel)
      } message: {
        Text("Everything in it is deleted on all your devices. This can’t be undone.", tableName: "Workspace")
      }
  }

  @ViewBuilder
  private var content: some View {
    switch trash.state {
    case .loading: ShadowLoading(Text("Loading", tableName: "Workspace"))
    case .failed(let failure): LibraryFailure(failure: failure, identifier: LibraryAccessibilityID.trashRetry) { attempt += 1 }
    case .loaded(let list): if list.isEmpty { nothing } else { self.list(list) }
    }
  }

  private var nothing: some View {
    ShadowContentUnavailable(
      Text("The trash is empty", tableName: "Workspace"), systemImage: "trash", message: Text("Pages you delete wait here before they are gone.", tableName: "Workspace"),
      identifier: LibraryAccessibilityID.trashNothing)
  }

  private func list(_ list: TrashList) -> some View {
    let found = found(in: list)
    return List {
      Section {
        ForEach(found) { item in
          TrashRow(item: item, today: services.day.today, open: { window.navigator.push(.page(item.id)) }, restore: { actions.restore([item.id]) }, delete: { deleting = item })
        }
        if found.isEmpty {
          ShadowContentUnavailable(Text("Nothing in the trash matches", tableName: "Workspace"), kind: .noResults).frame(maxWidth: .infinity).listRowSeparator(.hidden)
        }
      } footer: {
        if let days = services.library.settings?.trashDays { ShadowSectionFooter(keeps(days)) }
      }
    }
    .screenListStyle()
    .searchable(text: $query, prompt: Text("Search the trash", tableName: "Workspace"))
  }

  private func keeps(_ days: Int) -> Text {
    days > 0
      ? Text("Pages stay here for at least \(days) days. Then they are deleted for good.", tableName: "Workspace")
      : Text("Pages stay in the trash until you delete them.", tableName: "Workspace")
  }

  private func found(in list: TrashList) -> [TrashList.Item] {
    let text = query.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !text.isEmpty else { return list.items }
    return list.items.filter { item in ([item.page] + item.path).contains { PageWords.title($0).localizedStandardContains(text) } }
  }

  private func empty() {
    window.perform(LibraryErrors.headline) {
      let deleted = try await PageWrites(services.workspace).emptyTrash()
      window.say(LocalizedStringResource("Deleted \(deleted.pages) pages for good.", table: "Workspace"), systemImage: "trash.slash")
    }
  }
}

private struct TrashRow: View {
  let item: TrashList.Item
  let today: CivilDate
  let open: () -> Void
  let restore: () -> Void
  let delete: () -> Void
  @Environment(\.dynamicTypeSize) private var typeSize

  var body: some View {
    let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: Spacing.space2)) : AnyLayout(HStackLayout(spacing: Spacing.space2))
    layout {
      Button(action: open) {
        HStack(spacing: Spacing.space3) {
          PageIconView(icon: item.page.icon, variant: item.page.variant.known ?? .page, side: Spacing.space6)
          VStack(alignment: .leading, spacing: Spacing.space05) {
            PageWords.text(item.page).shadowFont(.body).foregroundStyle(ShadowColor.textPrimary).lineLimit(2)
            place.shadowFont(.footnote).foregroundStyle(ShadowColor.textSecondary).lineLimit(2)
            if let expiry { expiry.shadowFont(.footnote).foregroundStyle(ShadowColor.textSecondary) }
          }
          .frame(maxWidth: .infinity, alignment: .leading)
        }
        .contentShape(Rectangle())
      }
      .buttonStyle(.plain)
      .accessibilityElement(children: .combine)
      .accessibilityAddTraits(.isButton)
      .accessibilityIdentifier(LibraryAccessibilityID.trashRow(item.id))
      HStack(spacing: Spacing.space1) {
        IconButton(
          title: Text("Restore", tableName: "Workspace"), systemImage: "arrow.uturn.backward", identifier: LibraryAccessibilityID.trashRestore(item.id), action: restore)
        IconButton(
          title: Text("Delete Forever…", tableName: "Workspace"), systemImage: "trash", identifier: LibraryAccessibilityID.trashDelete(item.id), role: .destructive,
          action: delete)
      }
      .foregroundStyle(ShadowColor.textSecondary)
    }
    .padding(.vertical, Spacing.space1)
    .contextMenu {
      Group {
        Button(action: open) { Label(title: { Text("Open", tableName: "Workspace") }, icon: { Image(systemName: "arrow.up.forward") }) }
          .accessibilityIdentifier(LibraryAccessibilityID.trashMenuOpen)
        Button(action: restore) { Label(title: { Text("Restore", tableName: "Workspace") }, icon: { Image(systemName: "arrow.uturn.backward") }) }
          .accessibilityIdentifier(LibraryAccessibilityID.trashMenuRestore)
        Button(role: .destructive, action: delete) { Label(title: { Text("Delete Forever…", tableName: "Workspace") }, icon: { Image(systemName: "trash") }) }
          .accessibilityIdentifier(LibraryAccessibilityID.trashMenuDelete)
      }
      .shadowMenuContent()
    }
    .swipeActions(edge: .leading) {
      Button(action: restore) { Label(title: { Text("Restore", tableName: "Workspace") }, icon: { Image(systemName: "arrow.uturn.backward") }) }
        .tint(ShadowColor.accent)
        .accessibilityIdentifier(LibraryAccessibilityID.trashSwipeRestore)
    }
    .swipeActions(edge: .trailing, allowsFullSwipe: false) {
      // Without the destructive role, which would take the row away before the question is answered.
      Button(action: delete) { Label(title: { Text("Delete Forever…", tableName: "Workspace") }, icon: { Image(systemName: "trash") }) }
        .tint(ShadowColor.dangerSolid)
        .accessibilityIdentifier(LibraryAccessibilityID.trashSwipeDelete)
    }
  }

  /// Where restoring puts it, which is not always where it was.
  private var place: Text {
    switch item.home {
    case .itsPlace where item.path.isEmpty: Text("Goes back to the top of your workspace", tableName: "Workspace")
    case .itsPlace: Text("Goes back to \(PageWords.path(item.path))", tableName: "Workspace")
    case .topWhileParentIsTrashed: Text("Goes to the top of your workspace, unless you restore the page it was in first", tableName: "Workspace")
    case .top: Text("Goes to the top of your workspace, since the page it was in is gone", tableName: "Workspace")
    }
  }

  private var expiry: Text? {
    guard let expiresAt = item.expiresAt else { return nil }
    let day = CivilDate(Date(timeIntervalSince1970: TimeInterval(expiresAt) / 1000), in: .current)
    return day < today
      ? Text("Waiting to be deleted for good", tableName: "Workspace") : Text("Deleted for good: \(DateText.day(day, today: today)) or later", tableName: "Workspace")
  }
}
