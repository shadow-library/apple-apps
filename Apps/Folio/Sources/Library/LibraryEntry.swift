import FolioCore
import SwiftUI

struct WorkspaceSidebar: View {
  var body: some View { EmptyView() }
}

struct HomeScreen: View {
  var body: some View { EmptyView() }
}

struct TagScreen: View {
  let tag: TagID

  var body: some View { EmptyView() }
}

struct TrashScreen: View {
  var body: some View { EmptyView() }
}

struct NewPageSheet: View {
  let container: PageContainer

  var body: some View { EmptyView() }
}

struct MovePagesSheet: View {
  let pages: [PageID]

  var body: some View { EmptyView() }
}

struct PageTagsSheet: View {
  let page: PageID

  var body: some View { EmptyView() }
}

struct PageTagsField: View {
  let page: PageID

  var body: some View { EmptyView() }
}

/// A place in the workspace, chosen from its tree or by typing.
struct PagePicker: View {
  @Binding var selection: PageContainer
  /// Pages that cannot be chosen, with everything inside them.
  var excluding: Set<PageID> = []

  var body: some View { EmptyView() }
}

struct IconPicker: View {
  @Binding var selection: PageIcon?

  var body: some View { EmptyView() }
}

/// Everything that can be done with a page, for context menus and toolbars.
struct PageActionsMenu: View {
  let page: PageID

  var body: some View { EmptyView() }
}
