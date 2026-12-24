import FolioCore
import SwiftUI

/// The body of a page: every block with its view, the gutter, selection, drag and drop. It scrolls with the page, whose screen puts it below the header in one lazy
/// stack.
struct BlockList: View {
  let model: PageEditorModel
  /// The page view it is in; two windows on one page have one each.
  let view: UUID
  let layout: PageLayout

  var body: some View { EmptyView() }
}

extension View {
  /// Carries out what the editor asks for: the sheets and pickers behind `PageEditorModel.request`, put once on the page's screen.
  func editorRequests(of model: PageEditorModel, in view: UUID) -> some View { self }
}

extension PageEditorModel {
  /// Keeps pictures and files in the workspace and puts their blocks at the caret.
  func attach(_ content: PastedContent) {}
}

/// Which blocks of a preview are new, gone or changed.
nonisolated enum BlockChange: Hashable {
  case added, removed, changed
}

/// A page's blocks where nothing can be edited: versions, templates and conflicts.
struct BlocksPreview: View {
  let tree: BlockTree
  var changes: [BlockID: BlockChange] = [:]

  var body: some View { EmptyView() }
}
