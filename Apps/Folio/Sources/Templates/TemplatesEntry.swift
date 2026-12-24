import FolioCore
import SwiftUI

struct TemplatesScreen: View {
  var body: some View { EmptyView() }
}

struct TemplateScreen: View {
  let template: TemplateID

  var body: some View { EmptyView() }
}

struct TemplatePickerSheet: View {
  let target: TemplateTarget

  var body: some View { EmptyView() }
}

struct ConditionEditor: View {
  @Binding var condition: TemplateCondition?
  let fields: [FormField]

  var body: some View { EmptyView() }
}

struct SaveAsTemplateSheet: View {
  let page: PageID

  var body: some View { EmptyView() }
}

struct SaveBlocksSheet: View {
  let page: PageID
  let blocks: [BlockID]

  var body: some View { EmptyView() }
}
