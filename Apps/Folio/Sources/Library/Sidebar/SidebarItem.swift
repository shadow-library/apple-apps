import FolioCore

/// A row of the sidebar. A favorite is also in the tree, so its row there and the one among the favorites are told apart.
nonisolated enum SidebarItem: Hashable {
  case place(FolioPlace)
  case favorite(PageID)

  var place: FolioPlace {
    switch self {
    case .place(let place): place
    case .favorite(let page): .page(page)
    }
  }
}
