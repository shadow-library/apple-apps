import FolioCore
import ShadowDesignSystem
import SwiftUI

/// The page's headings, the one being read marked. Beside the page on a wide window, in a sheet on an iPhone.
struct PageOutlinePanel: View {
  let model: PageModel
  let editor: PageEditorModel
  let chosen: () -> Void
  @State private var outline: PageOutline?

  var body: some View {
    let entries = outline?.entries ?? []
    let current = OutlinePosition.current(entries.map { ($0.id, editor.line(of: $0.id)) }, in: editor.rows.map(\.id), top: model.topLine)
    ScrollViewReader { proxy in
      ScrollView {
        LazyVStack(alignment: .leading, spacing: 0) { ForEach(entries) { row($0, isCurrent: $0.id == current).id($0.id) } }.padding(Spacing.space3)
      }
      .onChange(of: current) { _, current in if let current { proxy.scrollTo(current) } }
    }
    .overlay {
      if outline?.entries.isEmpty == true {
        ShadowContentUnavailable(
          Text("No headings yet", tableName: "Page"), systemImage: "list.bullet.indent", message: Text("The headings of this page show up here.", tableName: "Page"),
          identifier: PageAccessibilityID.outlineEmpty)
      }
    }
    .task(id: editor.revision) { await read() }
    .accessibilityElement(children: .contain)
    .accessibilityLabel(Text("Outline", tableName: "Page"))
  }

  private func row(_ entry: PageOutline.Entry, isCurrent: Bool) -> some View {
    Button {
      model.show(heading: entry.id)
      chosen()
    } label: {
      Text(verbatim: entry.title)
        .shadowFont(entry.depth == 0 ? .body : .callout)
        .fontWeight(isCurrent ? .semibold : .regular)
        .foregroundStyle(isCurrent ? ShadowColor.accentText : entry.depth == 0 ? ShadowColor.textPrimary : ShadowColor.textSecondary)
        .lineLimit(2)
        .multilineTextAlignment(.leading)
        .padding(.leading, CGFloat(entry.depth) * Spacing.space4)
        .padding(.horizontal, Spacing.space2)
        .frame(maxWidth: .infinity, minHeight: IconButton.side, alignment: .leading)
        .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .accessibilityAddTraits(isCurrent ? .isSelected : [])
    .accessibilityIdentifier(PageAccessibilityID.heading(entry.id))
  }

  private func read() async {
    if outline != nil { try? await Task.sleep(for: .milliseconds(250)) }
    guard !Task.isCancelled else { return }
    let new = await Self.outline(of: editor.editor.tree)
    if new != outline { outline = new }
  }

  @concurrent
  private nonisolated static func outline(of tree: BlockTree) async -> PageOutline { PageOutline(of: tree) }
}

/// The outline as a sheet, for a window too narrow to have it beside the page.
struct PageOutlineSheet: View {
  let model: PageModel
  let editor: PageEditorModel
  @Environment(\.dismiss) private var dismiss

  var body: some View {
    PageOutlinePanel(model: model, editor: editor) { dismiss() }
      .shadowSheetHeader(
        Text("Outline", tableName: "Page"), contentInsets: .none,
        cancel: ShadowSheetCancel(Text("Done", tableName: "Page"), systemImage: "checkmark", identifier: PageAccessibilityID.outlineDone) { dismiss() }
      )
      .shadowSheetStyle(.partial)
  }
}
