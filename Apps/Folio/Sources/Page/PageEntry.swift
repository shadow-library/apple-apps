import FolioCore
import Observation
import SwiftUI

struct PageScreen: View {
  let page: PageID

  var body: some View { EmptyView() }
}

@MainActor
final class PageEditors {
  init(workspace: FolioWorkspace) {}

  func flush() async {}
}

/// Which blocks of a preview are new, gone or changed.
nonisolated enum BlockChange: Hashable {
  case added, removed, changed
}

struct BlocksPreview: View {
  let tree: BlockTree
  var changes: [BlockID: BlockChange] = [:]

  var body: some View { EmptyView() }
}
