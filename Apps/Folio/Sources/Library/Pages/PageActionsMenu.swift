import FolioCore
import SwiftUI

/// Everything that can be done with a page, for context menus and toolbars. A menu cannot hold a sheet, so what asks for more opens one in the window.
struct PageActionsMenu: View {
  let page: PageID
  /// What the caller knows of a page that the tree does not hold, such as a row, so that the menu is complete at once.
  var known: PageSummary?
  @Environment(FolioServices.self) private var services
  @Environment(FolioWindowModel.self) private var window
  @Environment(\.openWindow) private var openWindow
  @Environment(\.supportsMultipleWindows) private var supportsMultipleWindows

  var body: some View {
    let summary = services.library.summary(of: page) ?? known
    // A kind only a newer version knows can still be named, moved and put in the trash.
    let variant: PageVariant? = if let summary { summary.variant.known } else { .page }
    let isLocked = summary?.isLocked ?? false
    openItems
    if let variant { newItems(variant) }
    Section {
      item(Text("Rename…", tableName: "Workspace"), "pencil", LibraryAccessibilityID.menuRename) { window.navigator.sheet = .rename(page) }.disabled(isLocked)
      item(Text("Change Icon…", tableName: "Workspace"), "face.smiling", LibraryAccessibilityID.menuIcon) { window.navigator.sheet = .icon(page) }.disabled(isLocked)
      favoriteItem
      item(Text("Tags…", tableName: "Workspace"), "tag", LibraryAccessibilityID.menuTags) { window.navigator.sheet = .tags(page) }
    }
    Section {
      if variant != nil {
        item(Text("Duplicate", tableName: "Workspace"), "plus.square.on.square", LibraryAccessibilityID.menuDuplicate) { actions.duplicate(page) }
      }
      item(Text("Move to…", tableName: "Workspace"), "arrow.turn.down.right", LibraryAccessibilityID.menuMove) { window.navigator.sheet = .move([page]) }.disabled(isLocked)
    }
    if let variant { moreItems(variant, isLocked: isLocked) }
    Section {
      item(Text("Move to Trash", tableName: "Workspace"), "trash", LibraryAccessibilityID.menuTrash, role: .destructive) { actions.trash([page]) }
    }
  }

  private var actions: PageActions { PageActions(services: services, window: window) }

  @ViewBuilder
  private var openItems: some View {
    let isHere = window.navigator.page == page
    if !isHere || supportsMultipleWindows {
      Section {
        if !isHere { item(Text("Open", tableName: "Workspace"), "arrow.up.forward", LibraryAccessibilityID.menuOpen) { window.navigator.open(.page(page)) } }
        if supportsMultipleWindows {
          item(Text("Open in New Window", tableName: "Workspace"), "macwindow.badge.plus", LibraryAccessibilityID.menuNewWindow) {
            openWindow(id: FolioApp.pageWindow, value: FolioPlace.page(page))
          }
        }
      }
    }
  }

  private func newItems(_ variant: PageVariant) -> some View {
    Section {
      switch variant {
      case .page:
        item(Text("New Subpage", tableName: "Workspace"), "doc.badge.plus", LibraryAccessibilityID.menuNewInside) { actions.new(.page, in: .page(page)) }
      case .folder:
        item(Text("New Page", tableName: "Workspace"), "doc.badge.plus", LibraryAccessibilityID.menuNewInside) { actions.new(.page, in: .page(page)) }
        item(Text("New Folder", tableName: "Workspace"), "folder.badge.plus", LibraryAccessibilityID.menuNewFolder) { actions.new(.folder, in: .page(page)) }
      case .database:
        item(Text("New Row", tableName: "Workspace"), "plus.rectangle", LibraryAccessibilityID.menuNewInside) { actions.new(.page, in: .database(page)) }
      }
    }
  }

  @ViewBuilder
  private var favoriteItem: some View {
    if services.library.isFavorite(page) {
      item(Text("Remove from Favorites", tableName: "Workspace"), "star.slash", LibraryAccessibilityID.menuFavorite) { actions.setFavorite(false, page) }
    } else {
      item(Text("Add to Favorites", tableName: "Workspace"), "star", LibraryAccessibilityID.menuFavorite) { actions.setFavorite(true, page) }
    }
  }

  private func moreItems(_ variant: PageVariant, isLocked: Bool) -> some View {
    Section {
      if variant != .folder {
        item(Text("Save as Template…", tableName: "Workspace"), "square.on.square.dashed", LibraryAccessibilityID.menuTemplate) {
          window.navigator.sheet = .saveAsTemplate(page)
        }
      }
      if variant == .page {
        item(Text("Version History…", tableName: "Workspace"), "clock.arrow.circlepath", LibraryAccessibilityID.menuHistory) { window.navigator.sheet = .history(page) }
      }
      item(Text("Export…", tableName: "Workspace"), "square.and.arrow.up", LibraryAccessibilityID.menuExport) { window.navigator.sheet = .export(.pages([page])) }
      if variant != .folder {
        if isLocked {
          item(Text("Unlock", tableName: "Workspace"), "lock.open", LibraryAccessibilityID.menuLock) { actions.setLocked(false, page) }
        } else {
          item(Text("Lock", tableName: "Workspace"), "lock", LibraryAccessibilityID.menuLock) { actions.setLocked(true, page) }
        }
      }
    }
  }

  private func item(_ title: Text, _ systemImage: String, _ identifier: String, role: ButtonRole? = nil, action: @escaping () -> Void) -> some View {
    Button(role: role, action: action) {
      Label {
        title
      } icon: {
        Image(systemName: systemImage)
      }
    }
    .accessibilityIdentifier(identifier)
  }
}
