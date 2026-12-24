import FolioCore
import SwiftUI

struct BlockTextEditor: View {
  let block: BlockID
  let text: RichText
  let style: BlockTextStyle
  var focus: BlockTextFocus?
  var isEditable = true
  var undo: BlockTextUndo?
  let identifier: String
  var label: Text?
  let onEvent: (BlockTextEvent) -> Void

  var body: some View { Text(verbatim: text.plain) }
}

/// The same words where nothing can be edited: previews, versions and conflicts.
struct BlockTextLabel: View {
  let text: RichText
  let style: BlockTextStyle

  var body: some View { Text(verbatim: text.plain) }
}
